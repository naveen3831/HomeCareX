import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/catalog_provider.dart';

class ServerConnectionScreen extends StatefulWidget {
  const ServerConnectionScreen({super.key});

  @override
  State<ServerConnectionScreen> createState() => _ServerConnectionScreenState();
}

class _ServerConnectionScreenState extends State<ServerConnectionScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  bool _testing = false;
  bool? _lastOk;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ApiConstants.customBaseUrl ?? ApiConstants.baseUrl,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  String? get _normalizedPreview =>
      ApiConstants.tryNormalizeBaseUrl(_urlController.text);

  Future<void> _refreshAppProviders() async {
    CatalogProvider? catalog;
    AuthProvider? auth;
    try {
      catalog = context.read<CatalogProvider>();
    } catch (_) {}
    try {
      auth = context.read<AuthProvider>();
    } catch (_) {}

    if (catalog != null) {
      try {
        await catalog.fetchCatalog();
      } catch (_) {}
    }
    if (auth != null) {
      try {
        await auth.checkAuth();
      } catch (_) {}
    }
  }

  Future<void> _testAndConnect() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final normalized = _normalizedPreview;
    if (normalized == null) return;

    setState(() {
      _testing = true;
      _statusMessage = null;
      _lastOk = null;
    });

    final result = await ApiService.testConnection(candidateUrl: normalized);
    if (!mounted) return;

    if (result.ok) {
      await StorageService.saveCustomBaseUrl(normalized);
      ApiConstants.setCustomBaseUrl(normalized);
      ApiService.resetActiveBaseUrl();
      await ApiService.testConnection(candidateUrl: normalized);
      await _refreshAppProviders();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _lastOk = true;
        _statusMessage = result.message;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Connected to $normalized'),
          backgroundColor: const Color(0xFF15803D),
        ),
      );
    } else {
      setState(() {
        _testing = false;
        _lastOk = false;
        _statusMessage = result.message;
      });
    }
  }

  Future<void> _saveWithoutTest() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final normalized = _normalizedPreview;
    if (normalized == null) return;

    await StorageService.saveCustomBaseUrl(normalized);
    ApiConstants.setCustomBaseUrl(normalized);
    ApiService.resetActiveBaseUrl();
    if (!mounted) return;
    setState(() {
      _lastOk = true;
      _statusMessage = 'Saved backend URL: $normalized';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved backend URL: $normalized'),
        backgroundColor: AppColors.brand,
      ),
    );
  }

  Future<void> _useAutoDetect() async {
    setState(() {
      _testing = true;
      _statusMessage = null;
      _lastOk = null;
    });

    await StorageService.saveCustomBaseUrl(null);
    ApiConstants.clearCustomBaseUrl();
    ApiService.resetActiveBaseUrl();

    final result = await ApiService.testConnection();
    if (!mounted) return;

    if (result.ok) {
      await _refreshAppProviders();
      if (!mounted) return;
    }

    setState(() {
      _testing = false;
      _lastOk = result.ok;
      _urlController.text = result.resolvedUrl ?? ApiConstants.baseUrl;
      _statusMessage = result.ok
          ? 'Auto-detect connected: ${result.resolvedUrl}'
          : 'Auto-detect saved, but server is currently unreachable. ${result.message}';
    });
  }

  void _applyPreset(String url) {
    setState(() {
      _urlController.text = url;
      _lastOk = null;
      _statusMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isCustom = ApiConstants.customBaseUrl != null;
    final preview = _normalizedPreview;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Backend Server'),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.text,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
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
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.dns_outlined,
                        color: AppColors.brand,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Active Backend Endpoint',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ApiService.activeBaseUrl ?? ApiConstants.baseUrl,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isCustom
                            ? const Color(0xFFEFF6FF)
                            : const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isCustom ? 'Custom' : 'Auto',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isCustom
                              ? const Color(0xFF1D4ED8)
                              : const Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Default LAN IP: ${ApiConstants.lanHost}:${ApiConstants.port}',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Server IP Address or URL',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: '192.168.1.38 or http://192.168.1.38:5000',
                      prefixIcon: Icon(Icons.link_rounded),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter a server IP address or URL.';
                      }
                      if (ApiConstants.tryNormalizeBaseUrl(value) == null) {
                        return 'Enter a valid IP or http(s) URL.';
                      }
                      return null;
                    },
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'API Base: $preview',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'Quick Presets',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        label: const Text(
                          'LAN Wi-Fi (${ApiConstants.lanHost}:${ApiConstants.port})',
                        ),
                        onPressed: () =>
                            _applyPreset(ApiConstants.defaultLanBaseUrl),
                      ),
                      ActionChip(
                        label: const Text('USB / Localhost (127.0.0.1:5000)'),
                        onPressed: () =>
                            _applyPreset(ApiConstants.localBaseUrl),
                      ),
                      ActionChip(
                        label: const Text('Emulator (10.0.2.2:5000)'),
                        onPressed: () =>
                            _applyPreset(ApiConstants.emulatorBaseUrl),
                      ),
                    ],
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _lastOk == true
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _lastOk == true
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _lastOk == true
                                ? Icons.check_circle_rounded
                                : Icons.error_outline_rounded,
                            size: 18,
                            color: _lastOk == true
                                ? const Color(0xFF15803D)
                                : const Color(0xFFDC2626),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _statusMessage!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _lastOk == true
                                    ? const Color(0xFF166534)
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_lastOk == true) ...[
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.of(context).pop(true),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: const Text('Continue to App'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _testing ? null : _testAndConnect,
                      icon: _testing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.wifi_tethering_rounded),
                      label: Text(_testing ? 'Connecting...' : 'Test & Connect'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _testing ? null : _saveWithoutTest,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Save URL'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _testing ? null : _useAutoDetect,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Auto-Detect'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Connection Tips',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '• On Wi-Fi: ensure your phone and PC are on the same Wi-Fi network and backend is running on port 5000.\n'
                  '• On USB cable: run "adb reverse tcp:5000 tcp:5000" (or mobile/connect-mobile.ps1) and use 127.0.0.1:5000.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
