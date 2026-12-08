import 'package:flutter/material.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';

class PartnerServicesScreen extends StatefulWidget {
  final List<String> initialSkills;
  final Set<String>? initialEnabledServices;

  const PartnerServicesScreen({
    super.key,
    this.initialSkills = const ['General Service'],
    this.initialEnabledServices,
  });

  @override
  State<PartnerServicesScreen> createState() => _PartnerServicesScreenState();
}

class _ServiceCategory {
  final String name;
  final IconData icon;
  final Color iconColor;
  final List<String> services;

  const _ServiceCategory({
    required this.name,
    required this.icon,
    required this.iconColor,
    required this.services,
  });
}

class _PartnerServicesScreenState extends State<PartnerServicesScreen> {
  static const List<_ServiceCategory> _categories = [
    _ServiceCategory(
      name: 'Salon & Spa',
      icon: Icons.spa_outlined,
      iconColor: Color(0xFFEC4899),
      services: [
        'At-Home Spa for Women',
        'Bridal Makeup',
        'Full Body Massage',
        'Haircut & Styling',
        "Men's Haircut & Grooming",
      ],
    ),
    _ServiceCategory(
      name: 'Appliance Repair & Service',
      icon: Icons.build_outlined,
      iconColor: Color(0xFF64748B),
      services: [
        'AC Service & Gas Refill',
        'Microwave Oven Repair',
        'RO/Water Purifier Service',
        'Refrigerator Repair',
        'Washing Machine Repair',
      ],
    ),
    _ServiceCategory(
      name: 'Home Cleaning',
      icon: Icons.cleaning_services_outlined,
      iconColor: Color(0xFFEA580C),
      services: [
        'Bathroom Deep Cleaning',
        'Deep Home Cleaning',
        'Full Home Sanitization',
        'Kitchen Deep Cleaning',
        'Sofa & Carpet Shampooing',
      ],
    ),
    _ServiceCategory(
      name: 'Electrical & Plumbing',
      icon: Icons.bolt_outlined,
      iconColor: Color(0xFFEAB308),
      services: [
        'Electrician Visit (General)',
        'Fan & Light Installation',
        'Geyser Installation & Repair',
        'Plumbing - Tap & Leak Repair',
        'Water Tank Cleaning',
      ],
    ),
    _ServiceCategory(
      name: 'Painting & Waterproofing',
      icon: Icons.format_paint_outlined,
      iconColor: Color(0xFFE11D48),
      services: [
        'Room Painting (per room)',
        'Terrace Waterproofing',
        'Texture Accent Wall',
      ],
    ),
    _ServiceCategory(
      name: 'Pest Control',
      icon: Icons.bug_report_outlined,
      iconColor: Color(0xFF334155),
      services: [
        'Bed Bug Treatment',
        'General Pest Control',
        'Mosquito Fogging',
        'Termite Treatment',
      ],
    ),
    _ServiceCategory(
      name: 'Carpentry & Furniture Assembly',
      icon: Icons.carpenter_outlined,
      iconColor: Color(0xFFBE185D),
      services: [
        'Door & Lock Repair',
        'Furniture Assembly',
        'Shelf & Curtain Rod Installation',
        'Wardrobe & Drawer Repair',
      ],
    ),
  ];

  static const Set<String> _defaultOnServices = {
    'Electrician Visit (General)',
    'Fan & Light Installation',
    'Geyser Installation & Repair',
    'Plumbing - Tap & Leak Repair',
    'Water Tank Cleaning',
  };

  late List<String> _skills;
  late Set<String> _savedServices;
  late Set<String> _enabledServices;
  List<_ServiceCategory> _activeCategories = List<_ServiceCategory>.from(_categories);
  final Map<String, String> _serviceIdByName = {};
  late Set<String> _expandedCategories = _categories.map((c) => c.name).toSet();
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _filterTab = 'all'; // 'all', 'on', 'off'
  bool _saving = false;

  static ({IconData icon, Color color}) _styleForCategory(String name) {
    final lower = name.toLowerCase();
    for (final c in _categories) {
      if (c.name.toLowerCase() == lower) {
        return (icon: c.icon, color: c.iconColor);
      }
    }
    if (lower.contains('salon') || lower.contains('spa')) {
      return (icon: Icons.spa_outlined, color: const Color(0xFFEC4899));
    }
    if (lower.contains('appliance')) {
      return (icon: Icons.build_outlined, color: const Color(0xFF64748B));
    }
    if (lower.contains('clean')) {
      return (icon: Icons.cleaning_services_outlined, color: const Color(0xFFEA580C));
    }
    if (lower.contains('electr') || lower.contains('plumb')) {
      return (icon: Icons.bolt_outlined, color: const Color(0xFFEAB308));
    }
    if (lower.contains('paint')) {
      return (icon: Icons.format_paint_outlined, color: const Color(0xFFE11D48));
    }
    if (lower.contains('pest')) {
      return (icon: Icons.bug_report_outlined, color: const Color(0xFF334155));
    }
    if (lower.contains('carpen')) {
      return (icon: Icons.carpenter_outlined, color: const Color(0xFFBE185D));
    }
    return (icon: Icons.home_repair_service_outlined, color: const Color(0xFF4F46E5));
  }

  @override
  void initState() {
    super.initState();
    _skills = widget.initialSkills.isNotEmpty
        ? List<String>.from(widget.initialSkills)
        : ['General Service'];
    _savedServices = Set<String>.from(
      widget.initialEnabledServices ?? _defaultOnServices,
    );
    _enabledServices = Set<String>.from(_savedServices);
    _loadServerServices();
  }

  Future<void> _loadServerServices() async {
    try {
      final results = await Future.wait([
        ApiService.get(ApiConstants.partnerServices),
        ApiService.get(ApiConstants.partnerSkills),
        ApiService.get(ApiConstants.categories),
      ]);
      if (!mounted) return;
      final svcRes = results[0];
      final skillsRes = results[1];
      final catsRes = results[2];

      final catNameById = <String, String>{};
      final rawCats = catsRes is List
          ? catsRes
          : (catsRes is Map
              ? (catsRes['items'] ?? catsRes['categories'] ?? catsRes['data'])
              : null);
      if (rawCats is List) {
        for (final c in rawCats.whereType<Map>()) {
          final cid = (c['id'] ?? c['_id'] ?? '').toString();
          final cname = (c['name'] ?? '').toString().trim();
          if (cid.isNotEmpty && cname.isNotEmpty) {
            catNameById[cid] = cname;
          }
        }
      }

      if (svcRes is Map) {
        final approved = svcRes['approved'];
        final selectedIds = svcRes['selectedIds'];
        final idByName = <String, String>{};
        final nameById = <String, String>{};
        final grouped = <String, List<String>>{};

        if (approved is List) {
          for (final item in approved.whereType<Map>()) {
            final id = (item['id'] ?? item['_id'] ?? '').toString();
            final name = (item['name'] ?? '').toString().trim();
            final catId = (item['categoryId'] ?? '').toString();
            final catName = catNameById[catId] ??
                (item['categoryName']?.toString().trim().isNotEmpty == true
                    ? item['categoryName'].toString().trim()
                    : 'Platform Services');
            if (id.isNotEmpty && name.isNotEmpty) {
              idByName[name] = id;
              idByName[name.toLowerCase()] = id;
              nameById[id] = name;
              grouped.putIfAbsent(catName, () => []).add(name);
            }
          }
        }
        final selectedNames = <String>{};
        if (selectedIds is List) {
          for (final id in selectedIds) {
            final name = nameById[id.toString()];
            if (name != null) selectedNames.add(name);
          }
        }
        setState(() {
          _serviceIdByName
            ..clear()
            ..addAll(idByName);
          if (grouped.isNotEmpty) {
            _activeCategories = grouped.entries.map((entry) {
              final style = _styleForCategory(entry.key);
              return _ServiceCategory(
                name: entry.key,
                icon: style.icon,
                iconColor: style.color,
                services: entry.value,
              );
            }).toList();
            _expandedCategories = _activeCategories.map((c) => c.name).toSet();
          }
          if (selectedIds is List && grouped.isNotEmpty) {
            _savedServices = Set<String>.from(selectedNames);
            _enabledServices = Set<String>.from(selectedNames);
          }
        });
      }

      if (skillsRes is Map) {
        final list = <String>[];
        if (skillsRes['approved'] is List) {
          for (final s in (skillsRes['approved'] as List)) {
            list.add(s.toString());
          }
        }
        if (skillsRes['requests'] is List) {
          for (final r in (skillsRes['requests'] as List).whereType<Map>()) {
            final name = r['name']?.toString();
            if (name != null && name.isNotEmpty && !list.contains(name)) {
              list.add(name);
            }
          }
        }
        if (list.isNotEmpty) {
          setState(() => _skills = list);
        }
      }
    } catch (e) {
      debugPrint('[PartnerServicesScreen] load error: $e');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int get _totalCount =>
      _activeCategories.fold<int>(0, (sum, cat) => sum + cat.services.length);

  int get _onCount => _enabledServices.length;

  int get _offCount => (_totalCount - _onCount).clamp(0, _totalCount);

  bool get _hasChanges {
    if (_enabledServices.length != _savedServices.length) return true;
    return !_enabledServices.containsAll(_savedServices);
  }

  void _toggleService(String service, bool value) {
    setState(() {
      if (value) {
        _enabledServices.add(service);
      } else {
        _enabledServices.remove(service);
      }
    });
  }

  void _toggleCategoryAll(_ServiceCategory cat, bool turnOn) {
    setState(() {
      if (turnOn) {
        _enabledServices.addAll(cat.services);
      } else {
        _enabledServices.removeAll(cat.services);
      }
    });
  }

  Future<void> _showAddSkillDialog() async {
    final controller = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add new skill'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. AC Repair, Deep Cleaning',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty) Navigator.of(ctx).pop(text);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (added != null && added.isNotEmpty && mounted) {
      if (added.length < 2 || added.length > 60) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Skill name must be between 2 and 60 characters.'),
            backgroundColor: Color(0xFFDC2626),
          ),
        );
        return;
      }
      final res = await ApiService.post(ApiConstants.partnerSkills, {'name': added});
      if (!mounted) return;
      if (res != null) {
        setState(() {
          if (!_skills.contains(added)) {
            _skills.add(added);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Skill "$added" submitted for admin approval.'),
            backgroundColor: const Color(0xFF15803D),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ApiService.lastError ?? 'Could not submit skill request.'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  Future<void> _saveChanges() async {
    if (!_hasChanges || _saving) return;
    if (_serviceIdByName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not sync service catalog with server. Please refresh and try again.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    setState(() => _saving = true);

    final serviceIds = <String>[];
    for (final name in _enabledServices) {
      final id = _serviceIdByName[name] ??
          _serviceIdByName[name.toLowerCase()] ??
          _serviceIdByName[name.replaceAll(' - ', ' – ').toLowerCase()];
      if (id != null && id.isNotEmpty && !serviceIds.contains(id)) {
        serviceIds.add(id);
      }
    }

    final res = await ApiService.patch(ApiConstants.partnerServices, {
      'serviceIds': serviceIds,
    });

    if (!mounted) return;
    if (res != null) {
      setState(() {
        _savedServices = Set<String>.from(_enabledServices);
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Services updated.'),
          backgroundColor: Color(0xFF15803D),
        ),
      );
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError ?? 'Could not update services.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _totalCount;
    final onCount = _onCount;
    final pct = total > 0 ? ((onCount * 100) / total).round() : 0;
    final q = _searchQuery.trim().toLowerCase();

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
                    onPressed: () => Navigator.of(context).pop(_enabledServices),
                    icon: const Icon(Icons.arrow_back_rounded, size: 22, color: Color(0xFF0F172A)),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Services',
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
                        const SnackBar(content: Text('No new service notifications.')),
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
            // Main scrollable body
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  // My services summary card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'My services',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'You get job requests only for services that are on.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: total > 0 ? onCount / total : 0,
                                strokeWidth: 4,
                                backgroundColor: const Color(0xFFE2E8F0),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF4F46E5),
                                ),
                              ),
                              Text(
                                '$pct%',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$onCount of $total',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const Text(
                              'on',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // My skills card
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'My skills',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'Skills you chose when joining. New skills need admin approval.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            ElevatedButton.icon(
                              onPressed: _showAddSkillDialog,
                              icon: const Icon(Icons.add, size: 15),
                              label: const Text(
                                'Add new skill',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _skills
                              .map(
                                (skill) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF2FF),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.settings_outlined,
                                        size: 13,
                                        color: Color(0xFF4338CA),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        skill,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF4338CA),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Search services input
                  TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search services',
                      hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFF94A3B8)),
                      prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFF94A3B8)),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF4F46E5)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // All / On / Off segmented filter
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(child: _buildFilterPill('all', 'All ($total)')),
                        Expanded(child: _buildFilterPill('on', 'On ($onCount)')),
                        Expanded(child: _buildFilterPill('off', 'Off ($_offCount)')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Category accordions
                  ..._activeCategories.map((cat) {
                    final filtered = cat.services.where((srv) {
                      if (q.isNotEmpty &&
                          !srv.toLowerCase().contains(q) &&
                          !cat.name.toLowerCase().contains(q)) {
                        return false;
                      }
                      final isOn = _enabledServices.contains(srv);
                      if (_filterTab == 'on' && !isOn) return false;
                      if (_filterTab == 'off' && isOn) return false;
                      return true;
                    }).toList();

                    if (filtered.isEmpty) return const SizedBox.shrink();

                    final catOnCount = cat.services
                        .where((srv) => _enabledServices.contains(srv))
                        .length;
                    final allCatOn = catOnCount == cat.services.length;
                    final isExpanded = _expandedCategories.contains(cat.name);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedCategories.remove(cat.name);
                                } else {
                                  _expandedCategories.add(cat.name);
                                }
                              });
                            },
                            child: Row(
                              children: [
                                Icon(cat.icon, size: 19, color: cat.iconColor),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        cat.name,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      Text(
                                        '$catOnCount of ${cat.services.length} on',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  isExpanded
                                      ? Icons.keyboard_arrow_up
                                      : Icons.keyboard_arrow_down,
                                  size: 20,
                                  color: const Color(0xFF64748B),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () => _toggleCategoryAll(cat, !allCatOn),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF4F46E5),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                  ),
                                  child: Text(
                                    allCatOn ? 'Turn all off' : 'Turn all on',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isExpanded) ...[
                            const SizedBox(height: 10),
                            ...filtered.map((srv) {
                              final isOn = _enabledServices.contains(srv);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isOn ? Colors.white : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isOn
                                        ? const Color(0xFFC7D2FE)
                                        : const Color(0xFFF1F5F9),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      cat.icon,
                                      size: 16,
                                      color: isOn
                                          ? cat.iconColor
                                          : const Color(0xFF94A3B8),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        srv,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: isOn
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: isOn
                                              ? const Color(0xFF0F172A)
                                              : const Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                    Switch(
                                      value: isOn,
                                      onChanged: (v) => _toggleService(srv, v),
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: const Color(0xFF4F46E5),
                                      inactiveThumbColor: Colors.white,
                                      inactiveTrackColor: const Color(0xFFCBD5E1),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            // Sticky bottom action bar: Reset + Save changes
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _hasChanges
                        ? () => setState(() {
                              _enabledServices = Set<String>.from(_savedServices);
                            })
                        : null,
                    child: Text(
                      'Reset',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _hasChanges
                            ? const Color(0xFF334155)
                            : const Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _hasChanges && !_saving ? _saveChanges : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _hasChanges
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFFA5B4FC),
                        disabledBackgroundColor: const Color(0xFFA5B4FC),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white,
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
                              'Save changes',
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

  Widget _buildFilterPill(String value, String label) {
    final selected = _filterTab == value;
    return InkWell(
      onTap: () => setState(() => _filterTab = value),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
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
            color: selected ? const Color(0xFF4338CA) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}

