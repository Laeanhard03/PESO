import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import 'peso_splash_screen.dart';

/// Where the applicant goes after the app introduction. "Get Started" leads
/// to [signIn] (the sign-in screen, which also links to Create account);
/// [browse] closes a replay from Settings.
enum OnboardingExit { createAccount, signIn, browse }

enum OnboardingArt { scan, match, apply }

/// One page of the app introduction. Each page shows a feature that is live
/// in the app, with made-up sample data.
class OnboardingPageData {
  const OnboardingPageData({
    required this.art,
    required this.title,
    required this.body,
  });

  final OnboardingArt art;
  final String title;
  final String body;
}

const List<OnboardingPageData> kOnboardingPages = <OnboardingPageData>[
  OnboardingPageData(
    art: OnboardingArt.scan,
    title: '1. Scan or Build Resume & NSRP Form 1',
    body:
        'I-scan ang dala mong resume o gumawa ng bago. Pupunan ng AI ang mga '
        'field ng iyong NSRP Form 1; suriin mo lang bago i-save.',
  ),
  OnboardingPageData(
    art: OnboardingArt.match,
    title: '2. Smart AI Job Matching',
    body:
        'Ipinapares ng AI ang iyong profile sa mga bakanteng trabaho sa '
        'Montalban at ipinapakita ang iyong match score.',
  ),
  OnboardingPageData(
    art: OnboardingArt.apply,
    title: '3. Apply & Track Status',
    body:
        'Mag-apply sa isang tap at subaybayan ang status ng iyong application '
        'sa Outcomes.',
  ),
];

/// Three-step introduction shown the first time the app opens (Android app
/// or Home Screen web app). [replay] is used from Settings, where the last
/// page only needs a "Done" button.
class AppOnboarding extends StatefulWidget {
  const AppOnboarding({
    super.key,
    required this.onExit,
    this.replay = false,
    this.pages = kOnboardingPages,
  });

  final ValueChanged<OnboardingExit> onExit;
  final bool replay;
  final List<OnboardingPageData> pages;

  @override
  State<AppOnboarding> createState() => _AppOnboardingState();
}

class _AppOnboardingState extends State<AppOnboarding> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _exiting = false;

  bool get _isLast => _page == widget.pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Duration get _pageDuration =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
      ? Duration.zero
      : const Duration(milliseconds: 320);

  void _goTo(int page) {
    if (_pageDuration == Duration.zero) {
      _controller.jumpToPage(page);
    } else {
      _controller.animateToPage(
        page,
        duration: _pageDuration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _exit(OnboardingExit exit) {
    if (_exiting) return;
    _exiting = true;
    widget.onExit(exit);
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.pages.length;
    final dark = context.isPesoDark;
    return Scaffold(
      key: const ValueKey('app-onboarding'),
      backgroundColor: context.pesoPageSurface,
      body: DecoratedBox(
        // A soft mint wash at the top, like the reference screens.
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              dark ? const Color(0xFF0C2418) : const Color(0xFFEAF8F0),
              context.pesoPageSurface,
            ],
            stops: const [0, 0.55],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  _TopBar(
                    step: _page + 1,
                    total: total,
                    showSkip: !_isLast,
                    onSkip: () => widget.replay
                        ? _exit(OnboardingExit.browse)
                        : _goTo(total - 1),
                  ),
                  Expanded(
                    child: PageView.builder(
                      key: const ValueKey('onboarding-pages'),
                      controller: _controller,
                      itemCount: total,
                      onPageChanged: (page) => setState(() => _page = page),
                      // Parallax: while swiping, the card and the text
                      // move at different speeds and fade between pages.
                      itemBuilder: (context, index) => AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) {
                          final position =
                              _controller.hasClients &&
                                  _controller.position.haveDimensions
                              ? _controller.page ?? _page.toDouble()
                              : _page.toDouble();
                          return _OnboardingPage(
                            data: widget.pages[index],
                            active: index == _page,
                            offset: (index - position).clamp(-1.0, 1.0),
                          );
                        },
                      ),
                    ),
                  ),
                  _Dots(count: total, active: _page),
                  const SizedBox(height: PesoTokens.space4),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      PesoTokens.space5,
                      0,
                      PesoTokens.space5,
                      PesoTokens.space5,
                    ),
                    // Next turns into Get Started with a soft cross-fade.
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.96,
                            end: 1,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<bool>(_isLast),
                        child: _isLast ? _finalActions() : _stepActions(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previousButton() => PesoButton(
    key: const ValueKey('onboarding-previous'),
    label: 'Previous',
    icon: Icons.arrow_back_rounded,
    variant: PesoButtonVariant.secondary,
    expand: true,
    onPressed: _page == 0 ? null : () => _goTo(_page - 1),
  );

  Widget _stepActions() {
    return Row(
      children: [
        Expanded(
          child: AnimatedOpacity(
            opacity: _page == 0 ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: _page == 0,
              child: _previousButton(),
            ),
          ),
        ),
        const SizedBox(width: PesoTokens.space3),
        Expanded(
          child: PesoButton(
            key: const ValueKey('onboarding-next'),
            label: 'Next',
            expand: true,
            onPressed: () => _goTo(_page + 1),
          ),
        ),
      ],
    );
  }

  Widget _finalActions() {
    return Row(
      children: [
        if (total > 1) ...[
          Expanded(child: _previousButton()),
          const SizedBox(width: PesoTokens.space3),
        ],
        Expanded(
          child: widget.replay
              ? PesoButton(
                  key: const ValueKey('onboarding-done'),
                  label: 'Done',
                  expand: true,
                  onPressed: () => _exit(OnboardingExit.browse),
                )
              : PesoButton(
                  key: const ValueKey('onboarding-get-started'),
                  label: 'Get Started',
                  expand: true,
                  onPressed: () => _exit(OnboardingExit.signIn),
                ),
        ),
      ],
    );
  }

  int get total => widget.pages.length;
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.step,
    required this.total,
    required this.showSkip,
    required this.onSkip,
  });

  final int step;
  final int total;
  final bool showSkip;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PesoTokens.space5,
        PesoTokens.space3,
        PesoTokens.space2,
        0,
      ),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            // The seal PNG has white corners; clip it to its circle.
            ClipOval(
              child: Image.asset(
                PesoSplashScreen.logoAsset,
                width: 32,
                height: 32,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: PesoTokens.space2),
            Expanded(
              child: Text(
                'Step $step of $total',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.pesoTextSecondary,
                ),
              ),
            ),
            if (showSkip)
              TextButton(
                key: const ValueKey('onboarding-skip'),
                onPressed: onSkip,
                style: TextButton.styleFrom(
                  foregroundColor: context.pesoLink,
                  minimumSize: const Size(64, 48),
                ),
                child: const Text(
                  'Skip',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({
    required this.data,
    required this.active,
    this.offset = 0,
  });

  final OnboardingPageData data;
  final bool active;

  /// -1..1: how far this page is from the centre while swiping.
  final double offset;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = PesoTokens.space5;
        // The art keeps its proportions and shrinks on short screens.
        final artHeight = math.max(
          math.min(
            (constraints.maxWidth - 4 * pad) / _kArtAspect,
            constraints.maxHeight * 0.5,
          ),
          120.0,
        );
        // The stage fills the space the text does not need, so tall phones
        // have no empty band above the card.
        final stageHeight = math.max(
          artHeight + 2 * pad,
          constraints.maxHeight - _kTextReserve,
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: pad),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              children: [
                const SizedBox(height: PesoTokens.space2),
                _Stage(
                  height: stageHeight,
                  // The card lags behind the swipe and settles back in.
                  child: Transform.translate(
                    offset: Offset(-offset * constraints.maxWidth * 0.35, 0),
                    child: Transform.scale(
                      scale: 1 - 0.08 * offset.abs(),
                      child: Opacity(
                        opacity: (1 - offset.abs() * 0.7).clamp(0.0, 1.0),
                        child: Padding(
                          padding: const EdgeInsets.all(pad),
                          child: SizedBox(
                            height: artHeight,
                            child: FittedBox(
                              child: _FeatureArt(art: data.art, active: active),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: PesoTokens.space6),
                // The text runs ahead of the swipe.
                Transform.translate(
                  offset: Offset(offset * constraints.maxWidth * 0.25, 0),
                  child: Opacity(
                    opacity: (1 - offset.abs() * 1.4).clamp(0.0, 1.0),
                    child: _texts(context),
                  ),
                ),
                const SizedBox(height: PesoTokens.space4),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _texts(BuildContext context) {
    return Column(
      children: [
        Semantics(
          header: true,
          child: Text(
            data.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 21,
              height: 1.25,
              fontWeight: FontWeight.w800,
              color: context.pesoTextPrimary,
              letterSpacing: -0.2,
            ),
          ),
        ),
        const SizedBox(height: PesoTokens.space3),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            data.body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              height: 1.5,
              color: context.pesoTextSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Animated feature art. Drawn at one design size and scaled with FittedBox,
// so it looks the same on every phone. Only transforms, opacity and small
// repaints are animated, so it stays smooth on slow devices.
// ---------------------------------------------------------------------------

const double _kArtWidth = 372;
const double _kArtHeight = 262;
const double _kArtAspect = _kArtWidth / _kArtHeight;

/// Colours of the reference screens, with a dark-mode variant.
class _ArtColors {
  _ArtColors(BuildContext context) : dark = context.isPesoDark;

  final bool dark;

  Color get card => dark ? const Color(0xFF13261C) : Colors.white;
  Color get cardBorder =>
      dark ? const Color(0xFF24402F) : const Color(0xFFDCE7EF);
  Color get panel => dark ? const Color(0xFF0F1F17) : const Color(0xFFF7FAFC);
  Color get panelBorder =>
      dark ? const Color(0xFF34503F) : const Color(0xFFC6D2DE);
  Color get mint => dark ? const Color(0xFF103222) : const Color(0xFFF0FBF5);
  Color get mintBorder =>
      dark ? const Color(0xFF2E7A50) : const Color(0xFFA8E6C4);
  Color get pill => dark ? const Color(0xFF184A30) : const Color(0xFFDDF6E8);
  Color get pillText =>
      dark ? const Color(0xFF8BE3B1) : const Color(0xFF0F7A43);
  Color get text => dark ? const Color(0xFFE7F2EC) : const Color(0xFF14271D);
  Color get muted => dark ? const Color(0xFF9DB3A7) : const Color(0xFF6B7C73);
  Color get faint => dark ? const Color(0xFF2A3D32) : const Color(0xFFE6ECF0);
  static const Color blue = Color(0xFF2F6FED);
  static const Color green = PesoTokens.brandGreenBright;
  static const Color amber = Color(0xFFE9B949);
}

class _FeatureArt extends StatefulWidget {
  const _FeatureArt({required this.art, required this.active});

  final OnboardingArt art;
  final bool active;

  @override
  State<_FeatureArt> createState() => _FeatureArtState();
}

class _FeatureArtState extends State<_FeatureArt>
    with SingleTickerProviderStateMixin {
  /// One run of the sequence; the last fifth is a pause before it repeats.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  )..addStatusListener(_onStatus);

  /// The sequence plays a few times, then rests on the finished picture.
  static const int _plays = 3;
  int _played = 0;

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !widget.active) return;
    _played++;
    if (_played < _plays) _c.forward(from: 0);
  }

  void _sync() {
    if (_reduceMotion) {
      _c.value = 1;
      return;
    }
    if (widget.active) {
      _played = 0;
      _c.forward(from: 0);
    } else {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_c.isAnimating && _c.value == 0) _sync();
  }

  @override
  void didUpdateWidget(_FeatureArt old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _ArtColors(context);
    final (IconData icon, String title, String pill) = switch (widget.art) {
      OnboardingArt.scan => (
        Icons.document_scanner_outlined,
        'Scan or Build Resume',
        'AI extraction',
      ),
      OnboardingArt.match => (
        Icons.auto_awesome_rounded,
        'AI Job Matching',
        'Job Feed',
      ),
      OnboardingArt.apply => (
        Icons.track_changes_rounded,
        'Apply & Track',
        'Outcomes',
      ),
    };
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Container(
          width: _kArtWidth,
          height: _kArtHeight,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.cardBorder, width: 1.5),
            boxShadow: colors.dark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x14006D37),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
          ),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              return Column(
                children: [
                  _ArtHeader(
                    icon: icon,
                    title: title,
                    pill: pill,
                    colors: colors,
                    pulse: widget.art == OnboardingArt.apply ? t : null,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: switch (widget.art) {
                      OnboardingArt.scan => _ScanArt(t: t, c: colors),
                      OnboardingArt.match => _MatchArt(t: t, c: colors),
                      OnboardingArt.apply => _ApplyArt(t: t, c: colors),
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Progress of [t] inside [start]–[end], eased; 0 before, 1 after.
double _seg(
  double t,
  double start,
  double end, [
  Curve curve = Curves.easeOutCubic,
]) {
  final v = ((t - start) / (end - start)).clamp(0.0, 1.0);
  return curve.transform(v);
}

/// A gentle 0..1..0 beat used for pulsing badges.
double _beat(double t, [double speed = 3]) =>
    0.5 - 0.5 * math.cos(2 * math.pi * speed * t);

TextStyle _ts(
  Color color,
  double size, [
  FontWeight weight = FontWeight.w500,
  double? spacing,
]) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.2,
  letterSpacing: spacing,
);

class _ArtHeader extends StatelessWidget {
  const _ArtHeader({
    required this.icon,
    required this.title,
    required this.pill,
    required this.colors,
    this.pulse,
  });

  final IconData icon;
  final String title;
  final String pill;
  final _ArtColors colors;

  /// When set, a live dot pulses inside the pill.
  final double? pulse;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: colors.pill,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: colors.pillText),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ts(colors.text, 14, FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 6),
                _SampleTag(colors: colors),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: colors.pill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pulse != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _ArtColors.green.withValues(
                        alpha: 0.4 + 0.6 * _beat(pulse!, 4),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(pill, style: _ts(colors.pillText, 10.5, FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SampleTag extends StatelessWidget {
  const _SampleTag({required this.colors});

  final _ArtColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Text('Sample', style: _ts(colors.muted, 8, FontWeight.w700)),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.child,
    required this.color,
    required this.border,
    this.padding = const EdgeInsets.all(8),
  });

  final Widget child;
  final Color color;
  final Color border;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// The round badge between the two panels.
class _CenterBadge extends StatelessWidget {
  const _CenterBadge({required this.icon, required this.scale, this.turn = 0});

  final IconData icon;
  final double scale;
  final double turn;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: scale,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: _ArtColors.blue,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: _ArtColors.blue.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Transform.rotate(
          angle: turn * 2 * math.pi,
          child: Icon(icon, size: 16, color: Colors.white),
        ),
      ),
    );
  }
}

/// Two panels side by side with a badge over the gap.
class _TwoPanels extends StatelessWidget {
  const _TwoPanels({
    required this.left,
    required this.right,
    required this.badge,
  });

  final Widget left;
  final Widget right;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        ),
        badge,
      ],
    );
  }
}

// --- 1. Scan or build resume & NSRP Form 1 ---------------------------------

class _ScanArt extends StatelessWidget {
  const _ScanArt({required this.t, required this.c});

  final double t;
  final _ArtColors c;

  static const _fields = <(String, String)>[
    ('SURNAME', 'DELA CRUZ'),
    ('FIRST NAME', 'JUAN'),
    ('SEX', 'Male'),
    ('CIVIL STATUS', 'Single'),
    ('PRESENT ADDRESS', 'Montalban, Rizal'),
    ('EMPLOYMENT STATUS', 'Unemployed'),
    ('PREFERRED OCCUPATION', '1. Office Staff  2. Team Leader'),
  ];

  @override
  Widget build(BuildContext context) {
    final resumeIn = _seg(t, 0, 0.14);
    final scan = _seg(t, 0.12, 0.42, Curves.easeInOut);
    final scanning = t > 0.1 && t < 0.44;
    final arrowPulse = t < 0.12 ? 0.0 : _beat(t, 6) * 0.14;
    final done = _seg(t, 0.8, 0.88, Curves.easeOutBack);

    final resume = Opacity(
      opacity: resumeIn,
      child: Transform.translate(
        offset: Offset(-24 * (1 - resumeIn), 0),
        child: _Panel(
          color: c.panel,
          border: c.panelBorder,
          padding: EdgeInsets.zero,
          child: Stack(
            children: [
              _ResumeSheet(c: c),
              if (scanning)
                Positioned(
                  left: 0,
                  right: 0,
                  top: scan * 190,
                  child: const _ScanLine(),
                ),
            ],
          ),
        ),
      ),
    );

    final form = _Panel(
      color: c.panel,
      border: c.panelBorder,
      padding: const EdgeInsets.all(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: BoxDecoration(
              border: Border.all(color: c.panelBorder),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              children: [
                Text('NSRP\nForm 1', style: _ts(c.text, 6.5, FontWeight.w800)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'PESO REGISTRATION FORM',
                    style: _ts(c.text, 6.5, FontWeight.w800),
                  ),
                ),
                Transform.scale(
                  scale: done,
                  child: const Icon(
                    Icons.check_circle_rounded,
                    size: 14,
                    color: _ArtColors.green,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          _FormSection(label: 'I. PERSONAL INFORMATION', c: c),
          const SizedBox(height: 3),
          for (var i = 0; i < 6; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(child: _field(i)),
                  const SizedBox(width: 3),
                  Expanded(child: _field(i + 1)),
                ],
              ),
            ),

          _FormSection(label: 'II. JOB PREFERENCE', c: c),
          const SizedBox(height: 3),
          _field(6),
        ],
      ),
    );

    return _TwoPanels(
      left: resume,
      right: form,
      badge: _CenterBadge(
        icon: Icons.arrow_forward_rounded,
        scale: 1 + arrowPulse,
      ),
    );
  }

  /// Each field is filled in turn after the scan finishes.
  Widget _field(int i) {
    final start = 0.44 + i * 0.05;
    return _FormField(
      label: _fields[i].$1,
      value: _fields[i].$2,
      fill: _seg(t, start, start + 0.07, Curves.linear),
      c: c,
    );
  }
}

class _ResumeSheet extends StatelessWidget {
  const _ResumeSheet({required this.c});

  final _ArtColors c;

  @override
  Widget build(BuildContext context) {
    final side = c.dark ? const Color(0xFF1C3326) : const Color(0xFFF2E6E3);
    Widget label(String text) => Container(
      margin: const EdgeInsets.only(top: 6, bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      color: c.card,
      child: Text(text, style: _ts(c.text, 5.5, FontWeight.w800, 0.3)),
    );
    Widget line(double width) => Container(
      width: width,
      height: 3,
      margin: const EdgeInsets.only(bottom: 3),
      decoration: BoxDecoration(
        color: c.faint,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 56,
          color: side,
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 48,
                decoration: BoxDecoration(
                  color: c.mint,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.card, width: 2),
                ),
                child: Icon(Icons.person_rounded, size: 30, color: c.muted),
              ),
              label('ABOUT ME'),
              line(40),
              line(30),
              label('CONTACT'),
              line(38),
              line(28),
              label('SKILLS'),
              line(36),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(7, 8, 6, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Juan',
                  style: _ts(
                    c.text,
                    11,
                    FontWeight.w500,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
                Text('DELA CRUZ', style: _ts(c.text, 9, FontWeight.w800, 0.4)),
                Text(
                  'SALES & ADMIN',
                  style: _ts(c.muted, 5.5, FontWeight.w600),
                ),
                const SizedBox(height: 6),
                label('WORK EXPERIENCE'),
                Text('Team Leader', style: _ts(c.text, 6, FontWeight.w700)),
                Text('2020-25', style: _ts(c.muted, 5.5)),
                const SizedBox(height: 3),
                Text('Admin Staff', style: _ts(c.text, 6, FontWeight.w700)),
                Text('2018-20', style: _ts(c.muted, 5.5)),
                label('EDUCATION'),
                Text('BSBA Management', style: _ts(c.text, 6, FontWeight.w700)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ScanLine extends StatelessWidget {
  const _ScanLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 14,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x002ECC71), Color(0x552ECC71)],
        ),
        border: Border(bottom: BorderSide(color: _ArtColors.green, width: 2)),
      ),
    );
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({required this.label, required this.c});

  final String label;
  final _ArtColors c;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: c.faint,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(label, style: _ts(c.text, 6, FontWeight.w800)),
    );
  }
}

class _FormField extends StatelessWidget {
  const _FormField({
    required this.label,
    required this.value,
    required this.fill,
    required this.c,
  });

  final String label;
  final String value;

  /// 0 = empty, 1 = fully typed.
  final double fill;
  final _ArtColors c;

  @override
  Widget build(BuildContext context) {
    final shown = value.substring(0, (value.length * fill).round());
    final filled = fill >= 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
      decoration: BoxDecoration(
        color: fill > 0 ? c.mint : c.card,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: fill > 0 && !filled ? _ArtColors.green : c.panelBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            color: c.pill,
            child: Text(label, style: _ts(c.pillText, 4.8, FontWeight.w800)),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 9,
            child: Text(
              shown,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: _ts(c.text, 7, FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// --- 2. Smart AI job matching -----------------------------------------------

class _MatchArt extends StatelessWidget {
  const _MatchArt({required this.t, required this.c});

  final double t;
  final _ArtColors c;

  static const _jobs = <(String, String, int)>[
    ('Office Staff', 'Sample Employer A', 94),
    ('Store Crew', 'Sample Employer B', 89),
    ('Field Sales Agent', 'Sample Employer C', 84),
  ];

  @override
  Widget build(BuildContext context) {
    final skills = ['Admin', 'MS Office', 'Customer service'];
    final profile = _Panel(
      color: c.panel,
      border: c.panelBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: c.pill,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text('JD', style: _ts(c.pillText, 11, FontWeight.w800)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Juan Dela Cruz',
                      style: _ts(c.text, 9.5, FontWeight.w700),
                    ),
                    Text(
                      'NSRP Form 1 saved',
                      style: _ts(c.pillText, 7, FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            'MATCHED SKILLS',
            style: _ts(c.muted, 6.5, FontWeight.w800, 0.3),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var i = 0; i < skills.length; i++)
                Transform.scale(
                  scale: _seg(
                    t,
                    0.04 + i * 0.06,
                    0.16 + i * 0.06,
                    Curves.easeOutBack,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.mint,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: c.mintBorder, width: 1.5),
                    ),
                    child: Text(
                      skills[i],
                      style: _ts(c.text, 6.8, FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.panelBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 11,
                      color: _ArtColors.green,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'Montalban, Rizal',
                      style: _ts(c.text, 7, FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                // A shimmer that sweeps while vacancies are searched.
                SizedBox(
                  height: 3,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final x = _seg(t, 0.1, 0.8, Curves.easeInOut);
                      return Stack(
                        children: [
                          Container(color: c.faint),
                          Positioned(
                            left: (box.maxWidth - 40) * x,
                            width: 40,
                            top: 0,
                            bottom: 0,
                            child: Container(color: _ArtColors.green),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final vacancies = _Panel(
      color: c.mint,
      border: c.mintBorder,
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TOP VACANCIES',
                  style: _ts(c.pillText, 6.5, FontWeight.w800, 0.3),
                ),
              ),
              Text('Montalban', style: _ts(c.pillText, 6.5, FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 5),
          for (var i = 0; i < _jobs.length; i++) ...[
            Expanded(child: _vacancy(i)),
            if (i < _jobs.length - 1) const SizedBox(height: 5),
          ],
        ],
      ),
    );

    return _TwoPanels(
      left: profile,
      right: vacancies,
      badge: _CenterBadge(
        icon: Icons.auto_awesome_rounded,
        scale: 1 + _beat(t, 5) * 0.1,
        turn: _seg(t, 0, 0.8, Curves.easeInOut),
      ),
    );
  }

  Widget _vacancy(int i) {
    final (title, employer, score) = _jobs[i];
    final enter = _seg(t, 0.14 + i * 0.1, 0.32 + i * 0.1);
    final bar = _seg(t, 0.4 + i * 0.08, 0.66 + i * 0.08, Curves.easeOutCubic);
    final top = i == 0;
    return Opacity(
      opacity: enter,
      child: Transform.translate(
        offset: Offset(30 * (1 - enter), 0),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: top ? c.mintBorder : c.panelBorder,
              width: top ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: _ts(c.text, 7.8, FontWeight.w800),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: top ? PesoTokens.brandGreen : c.faint,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${(score * bar).round()}% match',
                      style: _ts(
                        top ? Colors.white : c.text,
                        6,
                        FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              Text(employer, style: _ts(c.muted, 6)),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    children: [
                      Container(color: c.faint),
                      FractionallySizedBox(
                        widthFactor: score / 100 * bar,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: top
                                  ? const [
                                      PesoTokens.brandGreen,
                                      _ArtColors.amber,
                                    ]
                                  : const [
                                      PesoTokens.brandGreen,
                                      _ArtColors.green,
                                    ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- 3. Apply and track status ----------------------------------------------

class _ApplyArt extends StatelessWidget {
  const _ApplyArt({required this.t, required this.c});

  final double t;
  final _ArtColors c;

  static const _statuses = <(String, String, IconData, Color)>[
    ('Saved', 'Application saved to your account', Icons.bookmark_added_outlined, _ArtColors.amber),
    (
      'Sent to PESO',
      'Email sent to PESO Montalban',
      Icons.mark_email_read_rounded,
      _ArtColors.green,
    ),
    (
      'Wait for PESO',
      'PESO will contact you for next steps',
      Icons.phone_in_talk_outlined,
      _ArtColors.green,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // The Apply button is tapped, then each status lights in turn.
    final press = _seg(t, 0.14, 0.2) - _seg(t, 0.2, 0.26);
    final ripple = _seg(t, 0.16, 0.34, Curves.easeOut);
    final applied = t >= 0.24;

    final job = _Panel(
      color: c.panel,
      border: c.panelBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: c.mint,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: c.mintBorder, width: 1.5),
            ),
            child: Text(
              '94% match',
              style: _ts(c.pillText, 7, FontWeight.w800),
            ),
          ),
          const SizedBox(height: 6),
          Text('Office Staff', style: _ts(c.text, 10, FontWeight.w800)),
          Text('Sample Employer A · Montalban', style: _ts(c.muted, 6.5)),
          const SizedBox(height: 6),
          Container(height: 3, color: c.faint),
          const Spacer(),
          Row(
            children: [
              Text('Salary:', style: _ts(c.muted, 7)),
              const Spacer(),
              Text('₱18k–₱22k', style: _ts(c.text, 8, FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: c.mint,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: c.mintBorder, width: 1.5),
            ),
            child: Row(
              children: [
                Icon(Icons.description_outlined, size: 10, color: c.pillText),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'NSRP Form 1 attached',
                    style: _ts(c.text, 6.8, FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          Transform.scale(
            scale: 1 - 0.06 * press,
            child: Container(
              width: double.infinity,
              height: 26,
              decoration: BoxDecoration(
                color: applied ? PesoTokens.brandGreen : _ArtColors.blue,
                borderRadius: BorderRadius.circular(99),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Tap ripple.
                  if (ripple > 0 && ripple < 1)
                    Container(
                      width: 160 * ripple,
                      height: 160 * ripple,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(
                          alpha: 0.35 * (1 - ripple),
                        ),
                      ),
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        applied
                            ? Icons.check_circle_rounded
                            : Icons.touch_app_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          applied ? 'Application saved' : 'Apply for this job',
                          style: _ts(Colors.white, 7.8, FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final status = _Panel(
      color: c.mint,
      border: c.mintBorder,
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'YOUR STATUS',
                  style: _ts(c.pillText, 6.5, FontWeight.w800, 0.3),
                ),
              ),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _ArtColors.green.withValues(
                    alpha: 0.4 + 0.6 * _beat(t, 4),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          for (var i = 0; i < _statuses.length; i++) ...[
            Expanded(child: _statusRow(i)),
            if (i < _statuses.length - 1) const SizedBox(height: 5),
          ],
        ],
      ),
    );

    return _TwoPanels(
      left: job,
      right: status,
      badge: _CenterBadge(
        icon: Icons.arrow_forward_rounded,
        scale: 1 + _beat(t, 5) * 0.1,
      ),
    );
  }

  Widget _statusRow(int i) {
    final (label, detail, icon, color) = _statuses[i];
    final on = _seg(t, 0.32 + i * 0.16, 0.42 + i * 0.16);
    // A step is finished once the next one lights up.
    final finished = i < _statuses.length - 1 && t >= 0.42 + (i + 1) * 0.16;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Color.lerp(c.card.withValues(alpha: 0.5), c.card, on),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Color.lerp(c.faint, color, on)!,
          width: 1 + on,
        ),
      ),
      child: Row(
        children: [
          Transform.scale(
            scale: 0.85 + 0.15 * on,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color.lerp(c.faint, color.withValues(alpha: 0.2), on),
              ),
              child: Icon(
                finished ? Icons.check_rounded : icon,
                size: 11,
                color: Color.lerp(c.muted, color, on),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Opacity(
              opacity: 0.45 + 0.55 * on,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}. $label',
                    style: _ts(c.text, 7.5, FontWeight.w800),
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ts(c.muted, 5.8),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${active + 1} of $count',
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == active ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == active ? context.pesoAccent : context.pesoBorder,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Room kept below the stage for the step title and description.
const double _kTextReserve = 236;

/// Soft green panel the sample screen sits on, with quiet light and rings
/// behind it.
class _Stage extends StatelessWidget {
  const _Stage({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ring = PesoTokens.brandGreen.withValues(alpha: dark ? 0.22 : 0.10);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [Color(0xFF123524), Color(0xFF0A2016)]
                : const [Color(0xFFDDF3E6), Color(0xFFF1FAF5)],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: -height * 0.18,
              right: -height * 0.22,
              child: _StageRing(size: height * 0.75, color: ring),
            ),
            Positioned(
              bottom: -height * 0.25,
              left: -height * 0.2,
              child: _StageRing(size: height * 0.6, color: ring),
            ),
            Align(
              alignment: const Alignment(0, -0.35),
              child: Container(
                width: height * 0.9,
                height: height * 0.9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: dark ? 0.06 : 0.55),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _StageRing extends StatelessWidget {
  const _StageRing({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: size * 0.09),
      ),
    );
  }
}
