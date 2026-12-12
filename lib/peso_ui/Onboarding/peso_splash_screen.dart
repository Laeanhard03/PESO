import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_theme.dart';

/// First screen of the app.
///
/// A choreographed intro: the PESO Montalban seal settles in on a breathing
/// halo, a gradient "match" ring sweeps closed around it, the name and the
/// three things the app does rise in on a stagger, and a comet keeps
/// orbiting the ring with a dot loader below while start-up finishes (the
/// gate keeps the splash about 5 seconds).
///
/// Everything is painted with transforms, opacity and one small custom
/// painter inside a RepaintBoundary, so it stays smooth on slow phones.
class PesoSplashScreen extends StatefulWidget {
  const PesoSplashScreen({super.key});

  static const String logoAsset = 'lib/assets/peso_app_icon.png';

  @override
  State<PesoSplashScreen> createState() => _PesoSplashScreenState();
}

class _PesoSplashScreenState extends State<PesoSplashScreen>
    with TickerProviderStateMixin {
  /// The one-time entrance.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  /// The calm loop that runs underneath: halo breathing, the orbiting comet
  /// and the loader dots.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  static const _features = <(IconData, String)>[
    (Icons.description_outlined, 'Resume & NSRP'),
    (Icons.auto_awesome_rounded, 'AI job match'),
    (Icons.task_alt_rounded, 'Apply & track'),
  ];

  bool _started = false;
  Timer? _fallbackStart;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _intro.value = 1;
      _ambient.stop();
    } else if (!_started) {
      _started = true;
      // Start once the seal is decoded so the entrance never shows an empty
      // circle; a slow decode only delays it briefly.
      _fallbackStart = Timer(const Duration(milliseconds: 600), _start);
      unawaited(
        precacheImage(
          const AssetImage(PesoSplashScreen.logoAsset),
          context,
        ).whenComplete(_start),
      );
    }
  }

  void _start() {
    _fallbackStart?.cancel();
    if (!mounted || _intro.status != AnimationStatus.dismissed) return;
    _intro.forward();
    _ambient.repeat();
  }

  @override
  void dispose() {
    _fallbackStart?.cancel();
    _intro.dispose();
    _ambient.dispose();
    super.dispose();
  }

  /// Progress of the entrance inside [start]–[end], eased.
  double _phase(double start, double end, [Curve curve = Curves.easeOutQuart]) {
    final t = ((_intro.value - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isPesoDark;
    final size = MediaQuery.sizeOf(context);
    final logoSize = (size.shortestSide * 0.30).clamp(100.0, 144.0);
    final ringSize = logoSize + 40;
    final top = dark ? const Color(0xFF0A2617) : PesoTokens.brandGreen;
    final bottom = dark ? const Color(0xFF04140B) : PesoTokens.brandGreenDeep;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: bottom,
      ),
      child: Scaffold(
        key: const ValueKey('peso-splash'),
        backgroundColor: bottom,
        // Scaffold gives its body loose constraints; expand so the gradient
        // and the centring use the whole screen, not the longest line.
        body: Container(
          constraints: const BoxConstraints.expand(),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [top, bottom],
            ),
          ),
          child: Semantics(
            label: 'Loading JobKonek',
            liveRegion: true,
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _ambient]),
              builder: (context, _) {
                final a = _ambient.value;
                final seal = _phase(0.0, 0.34);
                final ring = _phase(0.10, 0.52, Curves.easeInOutCubic);
                final title = _phase(0.34, 0.60);
                final tagline = _phase(0.42, 0.68);
                final loader = _phase(0.78, 1.0);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // A soft light that drifts slowly across the top.
                    Positioned(
                      left:
                          size.width * (0.1 + 0.2 * math.sin(a * 2 * math.pi)),
                      top: -size.width * 0.35,
                      child: IgnorePointer(
                        child: Container(
                          width: size.width * 0.9,
                          height: size.width * 0.9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Colors.white.withValues(alpha: 0.10 * seal),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Column(
                        children: [
                          const Spacer(flex: 3),
                          RepaintBoundary(
                            child: SizedBox.square(
                              dimension: ringSize + 40,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  // Breathing halo.
                                  Transform.scale(
                                    scale: 0.9 + 0.1 * seal + 0.06 * _wave(a),
                                    child: Container(
                                      width: ringSize + 36,
                                      height: ringSize + 36,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: RadialGradient(
                                          colors: [
                                            PesoTokens.brandGreenBright
                                                .withValues(alpha: 0.28 * seal),
                                            PesoTokens.brandGreenBright
                                                .withValues(alpha: 0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  CustomPaint(
                                    size: Size.square(ringSize),
                                    painter: _MatchRingPainter(
                                      progress: ring,
                                      orbit: a,
                                      orbitOpacity: _phase(0.5, 0.62),
                                    ),
                                  ),
                                  Opacity(
                                    opacity: _phase(0.0, 0.22),
                                    child: Transform.scale(
                                      scale: 0.82 + 0.18 * seal,
                                      child: _Seal(size: logoSize),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: PesoTokens.space4),
                          _rise(
                            title,
                            const Text(
                              'JobKonek',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -0.6,
                              ),
                            ),
                          ),
                          const SizedBox(height: PesoTokens.space1),
                          _rise(
                            tagline,
                            const Text(
                              'Trabaho sa PESO, Bayan ng Montalban',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: Color(0xD9FFFFFF),
                                letterSpacing: 0.1,
                              ),
                            ),
                          ),
                          const SizedBox(height: PesoTokens.space8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (var i = 0; i < _features.length; i++)
                                  _rise(
                                    _phase(0.54 + i * 0.08, 0.80 + i * 0.08),
                                    _FeatureChip(
                                      icon: _features[i].$1,
                                      label: _features[i].$2,
                                    ),
                                    distance: 10,
                                  ),
                              ],
                            ),
                          ),
                          const Spacer(flex: 4),
                          Opacity(
                            opacity: loader,
                            child: _DotLoader(
                              key: const ValueKey('peso-splash-progress'),
                              phase: a,
                            ),
                          ),
                          const SizedBox(height: PesoTokens.space5),
                          Opacity(
                            opacity: tagline * 0.9,
                            child: const Text(
                              'Public Employment Service Office',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Color(0x99FFFFFF),
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: PesoTokens.space6),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Fades a child in while it rises into place.
  static Widget _rise(double t, Widget child, {double distance = 14}) {
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, distance * (1 - t)),
        child: child,
      ),
    );
  }
}

/// A smooth 0..1..0 wave over one ambient cycle.
double _wave(double a) => 0.5 - 0.5 * math.cos(2 * math.pi * a);

class _Seal extends StatelessWidget {
  const _Seal({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.04),
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x4D001A0D),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      // The seal PNG has white corners; clip it to its circle.
      child: ClipOval(
        child: Image.asset(
          PesoSplashScreen.logoAsset,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'PESO Montalban official seal',
        ),
      ),
    );
  }
}

/// A ring that sweeps closed around the seal like a match bar filling up,
/// then keeps a soft comet orbiting while the app finishes loading.
class _MatchRingPainter extends CustomPainter {
  _MatchRingPainter({
    required this.progress,
    required this.orbit,
    required this.orbitOpacity,
  });

  final double progress;
  final double orbit;
  final double orbitOpacity;

  static const double _stroke = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - _stroke;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0x1FFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke,
    );
    if (progress <= 0) return;

    const start = -math.pi / 2;
    final sweep = 2 * math.pi * progress;
    // The sweep brightens towards its leading edge.
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: math.max(sweep, 0.001),
          colors: const [Color(0x332ECC71), PesoTokens.brandGreenBright],
          transform: const GradientRotation(start),
        ).createShader(rect),
    );
    if (progress < 1) {
      _dot(canvas, center, radius, start + sweep, 1);
    }

    // Once closed, a comet with a fading tail orbits the ring.
    if (orbitOpacity > 0) {
      final head = start + 2 * math.pi * orbit;
      const tail = math.pi * 0.7;
      canvas.drawArc(
        rect,
        head - tail,
        tail,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            startAngle: 0,
            endAngle: tail,
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.9 * orbitOpacity),
            ],
            transform: GradientRotation(head - tail),
          ).createShader(rect),
      );
      _dot(canvas, center, radius, head, orbitOpacity);
    }
  }

  void _dot(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    double opacity,
  ) {
    final p = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(
      p,
      9,
      Paint()..color = Colors.white.withValues(alpha: 0.18 * opacity),
    );
    canvas.drawCircle(
      p,
      4.5,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(_MatchRingPainter old) =>
      old.progress != progress ||
      old.orbit != orbit ||
      old.orbitOpacity != orbitOpacity;
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
        border: Border.all(color: const Color(0x2EFFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: PesoTokens.brandGreenBright),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// Three dots that rise and brighten in a travelling wave.
class _DotLoader extends StatelessWidget {
  const _DotLoader({super.key, required this.phase});

  final double phase;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Builder(
            builder: (context) {
              // Two waves per ambient cycle, each dot a little later.
              final w = _wave((phase * 2 - i * 0.18) % 1);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Transform.translate(
                  offset: Offset(0, -4 * w),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(
                        const Color(0x59FFFFFF),
                        PesoTokens.brandGreenBright,
                        w,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
