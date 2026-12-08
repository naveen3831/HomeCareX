import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/provider_lookup.dart';
import '../../providers/auth_provider.dart';
import '../../providers/partner_provider.dart';
import '../auth/login_screen.dart';
import 'partner_dashboard_screen.dart';

class _OnboardingStepContent {
  final String title;
  final String summary;
  final List<String> points;
  final String videoAsset;
  final List<({String asset, String caption})> photos;
  int get readSeconds => 8;

  const _OnboardingStepContent({
    required this.title,
    required this.summary,
    required this.points,
    required this.videoAsset,
    required this.photos,
  });
}

const List<_OnboardingStepContent> _demoSteps = [
  _OnboardingStepContent(
    title: 'Welcome to HomeCareX',
    summary: 'See how a job goes from request to payment.',
    points: [
      'Customers book a service in the app.',
      'We match the job to partners nearby.',
      'You choose which jobs to take.',
    ],
    videoAsset: 'assets/onboarding/step-1.mp4',
    photos: [
      (asset: 'assets/onboarding/step-1-a.jpg', caption: 'Customer books a service'),
      (asset: 'assets/onboarding/step-1-b.jpg', caption: 'You get a job request'),
    ],
  ),
  _OnboardingStepContent(
    title: 'Accept a job request',
    summary: 'Requests reach you as notifications.',
    points: [
      'Check service, place, time and your earning.',
      'Accept before the timer runs out.',
      'Decline if you cannot reach in time.',
    ],
    videoAsset: 'assets/onboarding/step-2.mp4',
    photos: [
      (asset: 'assets/onboarding/step-2-a.jpg', caption: 'Request with earning shown'),
      (asset: 'assets/onboarding/step-2-b.jpg', caption: 'Accept or decline'),
    ],
  ),
  _OnboardingStepContent(
    title: 'Travel and arrive',
    summary: 'Customers can follow you live.',
    points: [
      'Tap "On the way" when you leave.',
      'Use navigation to reach the address.',
      'Tap "Arrived" when you are at the door.',
    ],
    videoAsset: 'assets/onboarding/step-3.mp4',
    photos: [
      (asset: 'assets/onboarding/step-3-a.jpg', caption: 'Navigation to the customer'),
      (asset: 'assets/onboarding/step-3-b.jpg', caption: 'Mark yourself as arrived'),
    ],
  ),
  _OnboardingStepContent(
    title: 'Start the job safely',
    summary: 'A code and a photo prove you are on site.',
    points: [
      'Ask the customer for the 4-digit start code.',
      'Take a photo of the work area.',
      'You have 5 tries; wrong codes lock the job.',
    ],
    videoAsset: 'assets/onboarding/step-4.mp4',
    photos: [
      (asset: 'assets/onboarding/step-4-a.jpg', caption: 'Enter the start code'),
      (asset: 'assets/onboarding/step-4-b.jpg', caption: 'Photo of the work area'),
    ],
  ),
  _OnboardingStepContent(
    title: 'Do the work',
    summary: 'Follow the checklist and stay safe.',
    points: [
      'Tick each checklist item as you finish it.',
      'Add extra items or materials if needed.',
      'Use SOS any time you feel unsafe.',
    ],
    videoAsset: 'assets/onboarding/step-5.mp4',
    photos: [
      (asset: 'assets/onboarding/step-5-a.jpg', caption: 'Checklist while working'),
      (asset: 'assets/onboarding/step-5-b.jpg', caption: 'SOS button'),
    ],
  ),
  _OnboardingStepContent(
    title: 'Finish and get paid',
    summary: 'Complete the job and collect payment.',
    points: [
      'Tap "Complete job" when everything is done.',
      'Show the UPI QR or collect cash.',
      'Earnings reach your wallet and payouts.',
    ],
    videoAsset: 'assets/onboarding/step-6.mp4',
    photos: [
      (asset: 'assets/onboarding/step-6-a.jpg', caption: 'Payment QR for the customer'),
      (asset: 'assets/onboarding/step-6-b.jpg', caption: 'Earnings in your wallet'),
    ],
  ),
];

class PartnerOnboardingScreen extends StatefulWidget {
  /// Optional preloaded status map for widget tests.
  final Map<String, dynamic>? initialStatus;

  const PartnerOnboardingScreen({
    super.key,
    this.initialStatus,
  });

  @override
  State<PartnerOnboardingScreen> createState() => _PartnerOnboardingScreenState();
}

class _PartnerOnboardingScreenState extends State<PartnerOnboardingScreen> {
  bool _loading = true;
  String? _loadError;
  Map<String, dynamic>? _status;

  bool _savingStep = false;
  String? _stepError;
  bool _leaving = false;

  // Step playback / timer state
  VideoPlayerController? _videoController;
  bool _hasVideo = true;
  bool _videoDone = false;
  bool _muted = false;
  Duration _furthestPosition = Duration.zero;
  Timer? _readTimer;
  int _secondsLeft = 0;

  // Text-to-Speech
  final FlutterTts _tts = FlutterTts();
  bool _speaking = false;

  // Periodic polling while awaiting admin approval
  Timer? _approvalPollTimer;

  @override
  void initState() {
    super.initState();
    _initTts();
    if (widget.initialStatus != null) {
      _applyStatus(widget.initialStatus!);
    } else {
      _fetchStatus();
    }
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('en-IN');
      await _tts.setSpeechRate(0.48);
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      _tts.setCancelHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      _tts.setErrorHandler((_) {
        if (mounted) setState(() => _speaking = false);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _readTimer?.cancel();
    _approvalPollTimer?.cancel();
    _disposeVideo();
    try {
      _tts.stop();
    } catch (_) {}
    super.dispose();
  }

  void _disposeVideo() {
    final c = _videoController;
    _videoController = null;
    if (c != null) {
      c.removeListener(_onVideoTick);
      c.dispose();
    }
  }

  Future<void> _fetchStatus() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });

    final res = await ApiService.get(ApiConstants.partnerOnboarding);
    if (!mounted) return;

    if (res is Map) {
      _applyStatus(Map<String, dynamic>.from(res));
    } else {
      setState(() {
        _loading = false;
        _loadError = ApiService.lastError ??
            'Could not load the demo. Check your connection and try again.';
      });
    }
  }

  void _applyStatus(Map<String, dynamic> status) {
    final approved = status['approved'] == true;
    if (approved) {
      _approvalPollTimer?.cancel();
      context.maybeRead<PartnerProvider>()?.setOnboardingApproved(true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const PartnerDashboardScreen()),
        );
      });
      return;
    }

    final prevStep = _status?['currentStep'];
    final nextStep = status['currentStep'];
    final stage = (status['stage'] ?? '').toString();

    setState(() {
      _status = status;
      _loading = false;
      _loadError = null;
      _stepError = null;
    });

    if (stage == 'awaiting_approval') {
      _approvalPollTimer?.cancel();
      _approvalPollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted) _fetchStatus();
      });
    } else {
      _approvalPollTimer?.cancel();
    }

    if (nextStep is int && nextStep >= 1 && nextStep <= _demoSteps.length) {
      if (prevStep != nextStep || _videoController == null) {
        _setupStep(nextStep);
      }
    }
  }

  Future<void> _setupStep(int step) async {
    _readTimer?.cancel();
    _disposeVideo();
    try {
      await _tts.stop();
    } catch (_) {}

    final content = _demoSteps[step - 1];
    if (!mounted) return;

    setState(() {
      _speaking = false;
      _videoDone = false;
      _hasVideo = true;
      _furthestPosition = Duration.zero;
      _secondsLeft = content.readSeconds;
    });

    final controller = VideoPlayerController.asset(content.videoAsset);
    _videoController = controller;

    try {
      await controller.initialize();
      if (!mounted || _videoController != controller) {
        await controller.dispose();
        return;
      }
      await controller.setVolume(_muted ? 0.0 : 1.0);
      controller.addListener(_onVideoTick);
      setState(() {});
    } catch (_) {
      if (!mounted || _videoController != controller) return;
      _disposeVideo();
      setState(() => _hasVideo = false);
      _startReadTimer();
    }
  }

  void _onVideoTick() {
    final c = _videoController;
    if (c == null || !c.value.isInitialized || !mounted) return;

    final pos = c.value.position;
    final dur = c.value.duration;

    // Prevent skipping forward past furthest watched position + 500ms
    if (pos > _furthestPosition + const Duration(milliseconds: 1500)) {
      c.seekTo(_furthestPosition);
    } else if (pos > _furthestPosition) {
      _furthestPosition = pos;
    }

    if (dur > Duration.zero &&
        (pos >= dur - const Duration(milliseconds: 300) || c.value.isCompleted)) {
      if (!_videoDone) {
        setState(() => _videoDone = true);
      }
    } else {
      setState(() {});
    }
  }

  void _startReadTimer() {
    _readTimer?.cancel();
    _readTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  bool get _unlocked => _hasVideo ? _videoDone : _secondsLeft <= 0;

  Future<void> _togglePlayPause() async {
    final c = _videoController;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      if (c.value.position >= c.value.duration) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    final c = _videoController;
    setState(() => _muted = !_muted);
    if (c != null && c.value.isInitialized) {
      await c.setVolume(_muted ? 0.0 : 1.0);
    }
  }

  Future<void> _toggleListen(_OnboardingStepContent content) async {
    try {
      if (_speaking) {
        await _tts.stop();
        if (mounted) setState(() => _speaking = false);
        return;
      }
      await _tts.stop();
      setState(() => _speaking = true);
      final text = '${content.title}. ${content.summary} ${content.points.join('. ')}.';
      await _tts.speak(text);
    } catch (_) {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _handleNextStep(int step) async {
    if (!_unlocked || _savingStep) return;
    setState(() {
      _savingStep = true;
      _stepError = null;
    });

    final res = await ApiService.post(ApiConstants.partnerOnboardingComplete(step), {});
    if (!mounted) return;
    setState(() => _savingStep = false);

    if (res is Map) {
      final updated = Map<String, dynamic>.from(res);
      if (updated['completed'] != true && updated['currentStep'] == step) {
        setState(() {
          _stepError = 'Your progress was not saved. Please press Next step again.';
        });
      }
      _applyStatus(updated);
    } else {
      setState(() {
        _stepError = ApiService.lastError ?? 'Could not save your progress. Try again.';
      });
    }
  }

  Future<void> _handleLeave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _showCancelDialog(int step) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Leave the demo?',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        content: Text(
          'You will be logged out. Your progress is saved, so when you log in again you continue from step $step.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Color(0xFF64748B), height: 1.4),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F172A),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Keep going', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _handleLeave();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4338CA),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes;
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(child: CircularProgressIndicator(color: Color(0xFF4338CA))),
      );
    }

    if (_loadError != null) {
      final isSessionExpired =
          ApiService.lastStatusCode == 401 ||
          _loadError!.toLowerCase().contains('session has expired') ||
          _loadError!.toLowerCase().contains('log in again');

      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline_rounded, size: 42, color: Color(0xFFDC2626)),
                  const SizedBox(height: 12),
                  Text(
                    _loadError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13.5, color: Color(0xFFDC2626)),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: isSessionExpired
                        ? () async {
                            final auth = context.read<AuthProvider>();
                            final navigator = Navigator.of(context);
                            await auth.logout();
                            if (!mounted) return;
                            navigator.pushAndRemoveUntil(
                              MaterialPageRoute(builder: (_) => const LoginScreen()),
                              (route) => false,
                            );
                          }
                        : _fetchStatus,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4338CA),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(isSessionExpired ? 'Log in again' : 'Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final status = _status ?? {};
    final eligible = status['eligible'] == true;
    final stage = (status['stage'] ?? '').toString();
    final totalSteps = (status['totalSteps'] is int)
        ? status['totalSteps'] as int
        : _demoSteps.length;

    if (!eligible) {
      return _buildInfoGateScreen(
        icon: Icons.hourglass_top_rounded,
        iconColor: const Color(0xFF4338CA),
        title: 'Demo opens after approval',
        message: 'Once the admin approves your account, you will see how HomeCareX works here.',
      );
    }

    if (stage == 'awaiting_approval') {
      final user = context.watch<AuthProvider>().user;
      return _buildInfoGateScreen(
        icon: Icons.check_circle_rounded,
        iconColor: const Color(0xFF10B981),
        title: 'Training complete',
        message:
            'You finished all $totalSteps steps. An admin will check and approve your account. You can use the app after that.'
            '${user != null ? '\n\nSigned in as ${user.name}${user.email.isNotEmpty ? ' (${user.email})' : ''}' : ''}',
      );
    }

    final step = status['currentStep'] is int ? status['currentStep'] as int : null;
    if (status['completed'] == true ||
        step == null ||
        step < 1 ||
        step > _demoSteps.length) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle_rounded, size: 56, color: Color(0xFF10B981)),
                  const SizedBox(height: 14),
                  const Text(
                    'You are ready to start',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'You finished all $totalSteps steps. New job requests will appear on your home screen.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => const PartnerDashboardScreen()),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4338CA),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                    child: const Text('Go to home', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final content = _demoSteps[step - 1];
    final isLast = step == totalSteps;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Scrollable body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header: HOW HOMECAREX WORKS / Step X of 6 | x Cancel
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'HOW HOMECAREX WORKS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4338CA),
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Step $step of $totalSteps',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _showCancelDialog(step),
                          icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFF0F172A)),
                          label: const Text(
                            'Cancel',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Segmented 6-bar progress indicator
                    Row(
                      children: List.generate(totalSteps, (i) {
                        final Color barColor;
                        if (i + 1 < step) {
                          barColor = const Color(0xFF10B981); // Completed (Emerald)
                        } else if (i + 1 == step) {
                          barColor = const Color(0xFF4338CA); // Active (Indigo)
                        } else {
                          barColor = const Color(0xFFE2E8F0); // Upcoming (Slate)
                        }
                        return Expanded(
                          child: Container(
                            height: 6,
                            margin: EdgeInsets.only(right: i < totalSteps - 1 ? 6 : 0),
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        );
                      }),
                    ),

                    const SizedBox(height: 18),

                    // Step title & summary
                    Text(
                      content.title,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      content.summary,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF64748B),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Video Player
                    _buildVideoPlayer(content),

                    const SizedBox(height: 14),

                    // Listen button
                    OutlinedButton.icon(
                      onPressed: () => _toggleListen(content),
                      icon: Icon(
                        _speaking ? Icons.stop_rounded : Icons.volume_up_rounded,
                        size: 18,
                        color: const Color(0xFF0F172A),
                      ),
                      label: Text(
                        _speaking ? 'Stop' : 'Listen',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Bullet points
                    ...content.points.map(
                      (pt) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '•  ',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                            ),
                            Expanded(
                              child: Text(
                                pt,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: Color(0xFF1E293B),
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Photos revealed after video finishes
                    if (_unlocked) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'What it looks like',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: List.generate(content.photos.length, (idx) {
                          final photo = content.photos[idx];
                          return Expanded(
                            child: Container(
                              margin: EdgeInsets.only(right: idx == 0 ? 10 : 0),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AspectRatio(
                                    aspectRatio: 4 / 3,
                                    child: Image.asset(
                                      photo.asset,
                                      cacheWidth: 480,
                                      gaplessPlayback: true,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Center(
                                        child: Icon(Icons.image_outlined, color: Color(0xFF94A3B8)),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text(
                                      photo.caption,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Sticky Bottom Bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_stepError != null) ...[
                    Text(
                      _stepError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: (_unlocked && !_savingStep) ? () => _handleNextStep(step) : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4338CA),
                        disabledBackgroundColor: const Color(0xFFB4B0E5),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        _savingStep
                            ? 'Saving…'
                            : (isLast ? 'Finish demo' : 'Next step'),
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (!_unlocked) ...[
                    const SizedBox(height: 8),
                    Text(
                      _hasVideo
                          ? 'Watch the video to the end to continue.'
                          : 'Read this step to continue (${_secondsLeft}s).',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoPlayer(_OnboardingStepContent content) {
    final c = _videoController;
    if (!_hasVideo) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Center(
            child: Icon(Icons.play_circle_outline_rounded, size: 52, color: Color(0xFF64748B)),
          ),
        ),
      );
    }

    if (c == null || !c.value.isInitialized) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
        ),
      );
    }

    final pos = c.value.position;
    final dur = c.value.duration;
    final ratio = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: Colors.black,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              GestureDetector(
                onTap: _togglePlayPause,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: c.value.aspectRatio,
                    child: VideoPlayer(c),
                  ),
                ),
              ),
              if (!c.value.isPlaying)
                Center(
                  child: GestureDetector(
                    onTap: _togglePlayPause,
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.78),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: _togglePlayPause,
                          child: Icon(
                            c.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${_formatDuration(pos)} / ${_formatDuration(dur)}',
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: _toggleMute,
                          child: Icon(
                            _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 3.5,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoGateScreen({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String message,
  }) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 56, color: iconColor),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13.5, color: Color(0xFF64748B), height: 1.45),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: _fetchStatus,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      ),
                      child: const Text('Check again', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: _leaving ? null : _handleLeave,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4338CA),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      ),
                      child: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

