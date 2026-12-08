import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Defers non-critical post-open work (such as background API refreshes) until
/// the current route's entrance transition animation has completed so route
/// transitions stay lag-free. Returns a cancel callback safe to invoke in dispose().
VoidCallback runAfterRouteTransition(
  BuildContext context,
  VoidCallback action, {
  bool Function()? isMounted,
}) {
  var cancelled = false;
  VoidCallback? animRemover;

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (cancelled || (isMounted != null && !isMounted())) return;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.isCompleted) {
      action();
      return;
    }

    void onStatus(AnimationStatus status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        anim.removeStatusListener(onStatus);
        animRemover = null;
        if (!cancelled &&
            status == AnimationStatus.completed &&
            (isMounted == null || isMounted())) {
          action();
        }
      }
    }

    anim.addStatusListener(onStatus);
    animRemover = () => anim.removeStatusListener(onStatus);
  });

  return () {
    cancelled = true;
    animRemover?.call();
    animRemover = null;
  };
}

/// Fast, GPU-composited slide + fade page transition that avoids the heavy
/// full-screen zoom snapshotting of Material 3's default ZoomPageTransitionsBuilder.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  static final Animatable<Offset> _inSlideTween = Tween<Offset>(
    begin: const Offset(0.06, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  // Complete fade early so FadeTransition becomes a zero-cost passthrough
  // without an offscreen saveLayer for the bulk of the slide animation.
  static final Animatable<double> _inFadeTween = Tween<double>(
    begin: 0.25,
    end: 1.0,
  ).chain(CurveTween(curve: const Interval(0.0, 0.40, curve: Curves.easeOut)));

  static final Animatable<Offset> _outSlideTween = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(-0.04, 0),
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.isFirst) {
      return SlideTransition(
        position: secondaryAnimation.drive(_outSlideTween),
        child: RepaintBoundary(child: child),
      );
    }

    return SlideTransition(
      position: secondaryAnimation.drive(_outSlideTween),
      child: SlideTransition(
        position: animation.drive(_inSlideTween),
        child: FadeTransition(
          opacity: animation.drive(_inFadeTween),
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// Preserves visited tab state and scroll position like [IndexedStack],
/// while smoothly cross-fading and subtly sliding between tabs and pausing
/// tickers on offscreen tabs.
class SmoothTabStack extends StatefulWidget {
  final int currentIndex;
  final List<Widget> children;
  final Duration duration;
  final Curve curve;

  const SmoothTabStack({
    super.key,
    required this.currentIndex,
    required this.children,
    this.duration = const Duration(milliseconds: 220),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<SmoothTabStack> createState() => _SmoothTabStackState();
}

class _SmoothTabStackState extends State<SmoothTabStack>
    with SingleTickerProviderStateMixin {
  static const Animation<Offset> _zeroOffset =
      AlwaysStoppedAnimation<Offset>(Offset.zero);

  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;
  int? _previousIndex;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && _previousIndex != null) {
        if (mounted) {
          setState(() {
            _previousIndex = null;
          });
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant SmoothTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.curve != widget.curve) {
      _curvedAnimation.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
      );
    }
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previousIndex = oldWidget.currentIndex;
      _direction = widget.currentIndex >= oldWidget.currentIndex ? 1.0 : -1.0;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inFade = Tween<double>(begin: 0.35, end: 1.0).animate(_curvedAnimation);
    final inSlide = Tween<Offset>(
      begin: Offset(0.035 * _direction, 0),
      end: Offset.zero,
    ).animate(_curvedAnimation);
    final outFade = Tween<double>(begin: 1.0, end: 0.0).animate(_curvedAnimation);
    final outSlide = Tween<Offset>(
      begin: Offset.zero,
      end: Offset(-0.025 * _direction, 0),
    ).animate(_curvedAnimation);

    return Stack(
      fit: StackFit.expand,
      children: List.generate(widget.children.length, (i) {
        final isActive = i == widget.currentIndex;
        final isOutgoing = i == _previousIndex && _controller.isAnimating;
        final isVisible = isActive || isOutgoing;

        final Animation<double> opacityAnim;
        final Animation<Offset> slideAnim;
        if (isActive && _controller.isAnimating) {
          opacityAnim = inFade;
          slideAnim = inSlide;
        } else if (isOutgoing) {
          opacityAnim = outFade;
          slideAnim = outSlide;
        } else {
          opacityAnim = kAlwaysCompleteAnimation;
          slideAnim = _zeroOffset;
        }

        // Keep identical FadeTransition -> SlideTransition -> RepaintBoundary
        // nesting across idle and animating states so child widget State is preserved.
        return KeyedSubtree(
          key: ValueKey<int>(i),
          child: TickerMode(
            enabled: isActive,
            child: Offstage(
              offstage: !isVisible,
              child: IgnorePointer(
                ignoring: !isActive,
                child: FadeTransition(
                  opacity: opacityAnim,
                  child: SlideTransition(
                    position: slideAnim,
                    child: RepaintBoundary(child: widget.children[i]),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Swipeable horizontal tab switcher with smooth touch drag physics,
/// preserved tab state/scroll via [AutomaticKeepAliveClientMixin], paused
/// offscreen tickers (toggled after transition settles), and clean behavior
/// for both adjacent slides and non-adjacent bottom-nav jumps.
class SwipeableTabView extends StatefulWidget {
  final int currentIndex;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int> onIndexChanged;
  final ValueChanged<int>? onPageSettled;
  final ValueListenable<int>? indexListenable;
  final Duration duration;
  final Curve curve;
  final ScrollPhysics? physics;

  const SwipeableTabView({
    super.key,
    required this.currentIndex,
    required this.itemCount,
    required this.itemBuilder,
    required this.onIndexChanged,
    this.onPageSettled,
    this.indexListenable,
    this.duration = const Duration(milliseconds: 220),
    this.curve = Curves.easeOutCubic,
    this.physics,
  });

  @override
  State<SwipeableTabView> createState() => _SwipeableTabViewState();
}

class _SwipeableTabViewState extends State<SwipeableTabView>
    with SingleTickerProviderStateMixin {
  late PageController _pageController;
  late final AnimationController _jumpFadeController;
  late final Animation<double> _jumpFadeAnimation;
  late final ValueNotifier<int> _settledIndexNotifier;
  late int _lastReportedPage;

  int get _effectiveIndex =>
      widget.indexListenable?.value ?? widget.currentIndex;

  @override
  void initState() {
    super.initState();
    final initial = _effectiveIndex;
    _lastReportedPage = initial;
    _settledIndexNotifier = ValueNotifier<int>(initial);
    _pageController = PageController(initialPage: initial);
    _jumpFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
      value: 1.0,
    );
    _jumpFadeAnimation = Tween<double>(begin: 0.75, end: 1.0).animate(
      CurvedAnimation(parent: _jumpFadeController, curve: Curves.easeOut),
    );
    widget.indexListenable?.addListener(_onExternalIndexChanged);
  }

  void _onExternalIndexChanged() {
    final target = widget.indexListenable?.value;
    if (target == null || target == _lastReportedPage) return;
    _navigateToPage(target);
  }

  void _navigateToPage(int target) {
    final previous = _lastReportedPage;
    _lastReportedPage = target;
    if (!_pageController.hasClients) return;

    if ((target - previous).abs() == 1) {
      _pageController
          .animateToPage(
            target,
            duration: widget.duration,
            curve: widget.curve,
          )
          .whenComplete(() {
        if (mounted) _markSettled(_lastReportedPage);
      });
    } else {
      _pageController.jumpToPage(target);
      _jumpFadeController.forward(from: 0.0);
      _markSettled(target);
    }
  }

  void _markSettled(int page) {
    if (_settledIndexNotifier.value != page) {
      _settledIndexNotifier.value = page;
    }
    widget.onPageSettled?.call(page);
  }

  @override
  void didUpdateWidget(covariant SwipeableTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.indexListenable != widget.indexListenable) {
      oldWidget.indexListenable?.removeListener(_onExternalIndexChanged);
      widget.indexListenable?.addListener(_onExternalIndexChanged);
    }
    final nextIndex = _effectiveIndex;
    if (widget.indexListenable == null &&
        oldWidget.currentIndex != widget.currentIndex &&
        nextIndex != _lastReportedPage) {
      _navigateToPage(nextIndex);
    } else if (oldWidget.indexListenable != widget.indexListenable &&
        nextIndex != _lastReportedPage) {
      _navigateToPage(nextIndex);
    }
  }

  @override
  void dispose() {
    widget.indexListenable?.removeListener(_onExternalIndexChanged);
    _settledIndexNotifier.dispose();
    _jumpFadeController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 && notification is ScrollEndNotification) {
          _markSettled(_lastReportedPage);
        }
        return false;
      },
      child: FadeTransition(
        opacity: _jumpFadeAnimation,
        child: PageView.builder(
          controller: _pageController,
          itemCount: widget.itemCount,
          physics: widget.physics ??
              const PageScrollPhysics(parent: ClampingScrollPhysics()),
          onPageChanged: (page) {
            final current = _effectiveIndex;
            _lastReportedPage = page;
            if (page != current) {
              widget.onIndexChanged(page);
            }
          },
          itemBuilder: (context, index) {
            return _KeepAliveTabWrapper(
              key: ValueKey<int>(index),
              tabIndex: index,
              settledIndexListenable: _settledIndexNotifier,
              child: widget.itemBuilder(context, index),
            );
          },
        ),
      ),
    );
  }
}

class _KeepAliveTabWrapper extends StatefulWidget {
  final int tabIndex;
  final ValueListenable<int> settledIndexListenable;
  final Widget child;

  const _KeepAliveTabWrapper({
    super.key,
    required this.tabIndex,
    required this.settledIndexListenable,
    required this.child,
  });

  @override
  State<_KeepAliveTabWrapper> createState() => _KeepAliveTabWrapperState();
}

class _KeepAliveTabWrapperState extends State<_KeepAliveTabWrapper>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final boundaryChild = RepaintBoundary(child: widget.child);
    return ValueListenableBuilder<int>(
      valueListenable: widget.settledIndexListenable,
      child: boundaryChild,
      builder: (context, activeIndex, cachedChild) {
        return TickerMode(
          enabled: activeIndex == widget.tabIndex,
          child: cachedChild!,
        );
      },
    );
  }
}
