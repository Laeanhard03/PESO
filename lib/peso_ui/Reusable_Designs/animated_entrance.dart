import 'dart:async';

import 'package:flutter/material.dart';

class AnimatedEntrance extends StatefulWidget {
  const AnimatedEntrance({
    super.key,
    required this.child,
    this.delay = 0,
    this.duration = const Duration(milliseconds: 480),
    this.beginOffset = const Offset(0, 0.06),
  });

  final Widget child;
  final int delay;
  final Duration duration;
  final Offset beginOffset;

  @override
  State<AnimatedEntrance> createState() => _AnimatedEntranceState();
}

class _AnimatedEntranceState extends State<AnimatedEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _position;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _configureAnimations();
    _scheduleEntrance();
  }

  void _configureAnimations() {
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = curve;
    _position = Tween<Offset>(
      begin: widget.beginOffset,
      end: Offset.zero,
    ).animate(curve);
  }

  void _scheduleEntrance() {
    _delayTimer?.cancel();
    if (widget.delay <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_controller.isAnimating) _controller.forward();
      });
    } else {
      _delayTimer = Timer(Duration(milliseconds: widget.delay), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration ||
        oldWidget.beginOffset != widget.beginOffset) {
      _controller.duration = widget.duration;
      _controller.value = 0;
      _configureAnimations();
      _scheduleEntrance();
    } else if (oldWidget.delay != widget.delay) {
      _controller.value = 0;
      _scheduleEntrance();
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _position, child: widget.child),
    );
  }
}

class ScrollReveal extends StatefulWidget {
  const ScrollReveal({
    super.key,
    required this.child,
    required this.scrollController,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 700),
    this.beginOffset = const Offset(0, 0.06),
    this.zoom = false,
  });

  final Widget child;
  final ScrollController scrollController;
  final Duration delay;
  final Duration duration;
  final Offset beginOffset;
  final bool zoom;

  @override
  State<ScrollReveal> createState() => _ScrollRevealState();
}

class _ScrollRevealState extends State<ScrollReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _contentKey = GlobalKey();
  late final AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<double> _scale;
  late Animation<Offset> _offset;
  Timer? _delayTimer;
  bool _hasRevealed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _configureAnimations();
    widget.scrollController.addListener(_revealIfVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealIfVisible());
  }

  void _configureAnimations() {
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = curve;
    _offset = Tween<Offset>(
      begin: widget.beginOffset,
      end: Offset.zero,
    ).animate(curve);
    _scale = Tween<double>(
      begin: widget.zoom ? 0.96 : 1,
      end: 1,
    ).animate(curve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && !_hasRevealed) {
      _hasRevealed = true;
      _delayTimer?.cancel();
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant ScrollReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_revealIfVisible);
      widget.scrollController.addListener(_revealIfVisible);
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealIfVisible());
    }
    if (oldWidget.duration != widget.duration ||
        oldWidget.beginOffset != widget.beginOffset ||
        oldWidget.zoom != widget.zoom) {
      _controller.duration = widget.duration;
      _configureAnimations();
    }
  }

  void _revealIfVisible() {
    if (_hasRevealed || !mounted) return;
    final renderObject = _contentKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final top = renderObject.localToGlobal(Offset.zero).dy;
    final bottom = top + renderObject.size.height;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    if (top >= viewportHeight * 0.92 || bottom <= 0) return;

    _hasRevealed = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_revealIfVisible);
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    Widget child = KeyedSubtree(key: _contentKey, child: widget.child);
    child = ScaleTransition(scale: _scale, child: child);
    child = SlideTransition(position: _offset, child: child);
    return FadeTransition(opacity: _opacity, child: child);
  }
}

class HoverGlow extends StatefulWidget {
  const HoverGlow({
    super.key,
    required this.child,
    this.glowColor = const Color(0xFF2DCC71),
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
  });

  final Widget child;
  final Color glowColor;
  final BorderRadius borderRadius;

  @override
  State<HoverGlow> createState() => _HoverGlowState();
}

class _HoverGlowState extends State<HoverGlow> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(
          0,
          _hovering && !reducedMotion ? -2 : 0,
          0,
        ),
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          boxShadow: _hovering
              ? [
                  BoxShadow(
                    color: widget.glowColor.withValues(alpha: 0.22),
                    blurRadius: 24,
                    spreadRadius: 1,
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: widget.child,
      ),
    );
  }
}

class PulseGlow extends StatefulWidget {
  const PulseGlow({
    super.key,
    required this.child,
    this.glowColor = const Color(0xFFF2C94C),
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  final Widget child;
  final Color glowColor;
  final BorderRadius borderRadius;

  @override
  State<PulseGlow> createState() => _PulseGlowState();
}

class _PulseGlowState extends State<PulseGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _pulse = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 50),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  void _pulseOnHover() {
    if (!MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _pulseOnHover(),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final strength = _pulse.value;
          return Container(
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              boxShadow: strength <= 0
                  ? const <BoxShadow>[]
                  : [
                      BoxShadow(
                        color: widget.glowColor.withValues(
                          alpha: 0.32 * strength,
                        ),
                        blurRadius: 26 * strength,
                        spreadRadius: 2 * strength,
                      ),
                    ],
            ),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}
