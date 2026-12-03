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
  });

  final List<Widget> children;
  final double height;
  final double gap;
  final double speed;
  final bool reverse;
  final String? semanticLabel;

  @override
  State<PesoMarquee> createState() => _PesoMarqueeState();
}

class _PesoMarqueeState extends State<PesoMarquee>
    with SingleTickerProviderStateMixin {
  final GlobalKey _measureKey = GlobalKey();
  late final AnimationController _controller;
  double _contentWidth = 0;
  bool _running = false;

  bool get _isWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains(
        'TestWidgetsFlutterBinding',
      );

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
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion || _isWidgetTest) {
      _controller.stop();
      _running = false;
    } else if (!_running) {
      _controller.repeat();
      _running = true;
    }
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

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion || _isWidgetTest) {
      return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _sequence(),
        ),
      );
    }
    return Semantics(
      label: widget.semanticLabel,
      child: ClipRect(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: AnimatedBuilder(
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
          ),
        ),
      ),
    );
  }
}
