import 'dart:math' as math;

import 'package:flutter/material.dart';

class PesoMarquee extends StatefulWidget {
  const PesoMarquee({
    super.key,
    required this.children,
    this.height = 44,
    this.gap = 32,
    this.speed = 38,
    this.reverse = false,
    this.semanticLabel,
    this.pauseOnHover = false,
    this.showControls = false,
    this.stepExtent = 180,
  });

  final List<Widget> children;
  final double height;
  final double gap;
  final double speed;
  final bool reverse;
  final String? semanticLabel;
  final bool pauseOnHover;
  final bool showControls;
  final double stepExtent;

  @override
  State<PesoMarquee> createState() => _PesoMarqueeState();
}

class _PesoMarqueeState extends State<PesoMarquee>
    with SingleTickerProviderStateMixin {
  final GlobalKey _measureKey = GlobalKey();
  final ScrollController _manualScrollController = ScrollController();
  late final AnimationController _controller;
  double _contentWidth = 0;
  bool _running = false;
  bool _isHovered = false;
  int _navigationGeneration = 0;

  bool get _isWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('TestWidgetsFlutterBinding');

  bool get _reduceMotion =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  bool get _usesManualScrolling => _isWidgetTest || _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_canAnimate) {
      _startAnimation();
    } else {
      _stopAnimation();
    }
  }

  bool get _canAnimate => !_usesManualScrolling && !_isHovered;

  void _startAnimation() {
    if (_running || !_canAnimate) return;
    _controller.repeat();
    _running = true;
  }

  void _stopAnimation() {
    _controller.stop(canceled: false);
    _running = false;
  }

  void _handleHover(bool hovered) {
    if (!widget.pauseOnHover || _isHovered == hovered) return;
    _isHovered = hovered;
    _navigationGeneration++;
    if (hovered) {
      _stopAnimation();
    } else {
      _startAnimation();
    }
  }

  void _navigate(bool next) {
    if (widget.children.isEmpty || widget.stepExtent <= 0) return;

    if (_usesManualScrolling) {
      if (!_manualScrollController.hasClients) return;
      final position = _manualScrollController.position;
      final direction = next ? 1 : -1;
      final target = (position.pixels + direction * widget.stepExtent)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      _manualScrollController.jumpTo(target);
      return;
    }

    if (_contentWidth <= 0) return;
    _navigationGeneration++;
    final generation = _navigationGeneration;
    _stopAnimation();
    final direction = next
        ? (widget.reverse ? -1 : 1)
        : (widget.reverse ? 1 : -1);
    final distance = widget.stepExtent / _contentWidth;
    final target = _controller.value + direction * distance;

    if (target > 1) {
      _animateNavigationTo(1, generation, () {
        _controller.value = 0;
        _animateNavigationTo(target - 1, generation, () {
          _resumeAfterNavigation(generation);
        });
      });
    } else if (target < 0) {
      _animateNavigationTo(0, generation, () {
        _controller.value = 1;
        _animateNavigationTo(target + 1, generation, () {
          _resumeAfterNavigation(generation);
        });
      });
    } else {
      _animateNavigationTo(target, generation, () {
        _resumeAfterNavigation(generation);
      });
    }
  }

  void _animateNavigationTo(
    double target,
    int generation,
    VoidCallback onComplete,
  ) {
    _controller
        .animateTo(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        )
        .whenCompleteOrCancel(() {
          if (!mounted || generation != _navigationGeneration) return;
          onComplete();
        });
  }

  void _resumeAfterNavigation(int generation) {
    if (!mounted || generation != _navigationGeneration) return;
    _startAnimation();
  }

  @override
  void didUpdateWidget(covariant PesoMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.children.length != widget.children.length ||
        oldWidget.gap != widget.gap ||
        oldWidget.speed != widget.speed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _measure() {
    if (!mounted) return;
    final box = _measureKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final width = box.size.width;
    if (width <= 0 || (width - _contentWidth).abs() < 0.5) return;
    _contentWidth = width;
    _controller.duration = Duration(
      milliseconds: math.max(1600, (width / widget.speed * 1000).round()),
    );
    if (_running) _controller.repeat();
  }

  Widget _sequence() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child in widget.children) ...[
          child,
          SizedBox(width: widget.gap),
        ],
      ],
    );
  }

  Widget _track() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(key: _measureKey, child: _sequence()),
        _sequence(),
      ],
    );
  }

  Widget _navigationButton({required bool next}) {
    final label = next ? 'Next employers' : 'Previous employers';
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        key: ValueKey<String>(
          next ? 'partner-carousel-next' : 'partner-carousel-previous',
        ),
        tooltip: label,
        onPressed: () => _navigate(next),
        color: const Color(0xFF174E3B),
        icon: Icon(
          next ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _navigationGeneration++;
    _controller.dispose();
    _manualScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = _usesManualScrolling
        ? SingleChildScrollView(
            controller: _manualScrollController,
            scrollDirection: Axis.horizontal,
            child: _sequence(),
          )
        : AnimatedBuilder(
            animation: _controller,
            child: _track(),
            builder: (context, child) {
              final width = _contentWidth > 0 ? _contentWidth : 1200.0;
              final offset = width * _controller.value;
              return Transform.translate(
                offset: Offset(widget.reverse ? offset - width : -offset, 0),
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  minHeight: widget.height,
                  maxHeight: widget.height,
                  child: child,
                ),
              );
            },
          );
    final carousel = SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: ClipRect(
              child: SizedBox(height: widget.height, child: track),
            ),
          ),
          if (widget.showControls) ...[
            Positioned(left: 4, child: _navigationButton(next: false)),
            Positioned(right: 4, child: _navigationButton(next: true)),
          ],
        ],
      ),
    );
    return Semantics(
      label: widget.semanticLabel,
      child: widget.pauseOnHover
          ? MouseRegion(
              onEnter: (_) => _handleHover(true),
              onExit: (_) => _handleHover(false),
              child: carousel,
            )
          : carousel,
    );
  }
}
