import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'animated_entrance.dart';
import 'design_tokens.dart';
import 'peso_logo.dart';
import 'peso_images.dart';

class HeroSection extends StatefulWidget {
  const HeroSection({
    super.key,
    required this.onPrimaryTap,
    required this.onSecondaryTap,
    this.onProgramsTap,
    this.exploreJobsKey,
    this.createAccountKey,
    this.backgroundAsset = PesoImageAssets.heroCareer,
    this.compactBackgroundAsset = PesoImageAssets.targetHeroPortrait,
    this.bannerAsset = PesoImageAssets.targetHeroBanner,
  });

  final VoidCallback onPrimaryTap;
  final VoidCallback onSecondaryTap;
  final VoidCallback? onProgramsTap;
  final String backgroundAsset;
  final String? compactBackgroundAsset;
  final String bannerAsset;
  final GlobalKey? exploreJobsKey;
  final GlobalKey? createAccountKey;

  @override
  State<HeroSection> createState() => _HeroSectionState();
}

class _HeroSectionState extends State<HeroSection> with WidgetsBindingObserver {
  late final VideoPlayerController _videoController;
  bool _videoReady = false;
  bool _reducedMotion = false;
  bool _videoErrorReported = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _videoController = VideoPlayerController.asset(PesoImageAssets.heroVideo);
    _videoController.addListener(_handleVideoValue);
    unawaited(_initializeVideo());
  }

  Future<void> _initializeVideo() async {
    try {
      await _videoController.initialize();
      await _videoController.setLooping(true);
      await _videoController.setVolume(0);
      if (!mounted) return;
      setState(() => _videoReady = true);
      if (!_reducedMotion) await _videoController.play();
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    }
  }

  void _reportVideoError(String action, Object error, StackTrace stackTrace) {
    debugPrint('[HERO_VIDEO] Could not $action the hero video: $error');
    if (error is! UnimplementedError) debugPrintStack(stackTrace: stackTrace);
  }

  void _handleVideoValue() {
    final error = _videoController.value.errorDescription;
    if (error == null || _videoErrorReported) return;
    _videoErrorReported = true;
    debugPrint('[HERO_VIDEO] Playback failed: $error');
    if (mounted && _videoReady) setState(() => _videoReady = false);
  }

  Future<void> _setVideoPlayback(bool play) async {
    try {
      if (play) {
        await _videoController.play();
      } else {
        await _videoController.pause();
      }
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    }
  }

  Future<void> _disposeVideoController() async {
    try {
      await _videoController.dispose();
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion == reducedMotion) return;
    _reducedMotion = reducedMotion;
    if (_videoReady) unawaited(_setVideoPlayback(!reducedMotion));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_videoReady) return;
    unawaited(
      _setVideoPlayback(state == AppLifecycleState.resumed && !_reducedMotion),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _videoController.removeListener(_handleVideoValue);
    unawaited(_disposeVideoController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 700;
        final wide = constraints.maxWidth >= 1000;
        final background = compact
            ? widget.compactBackgroundAsset ?? widget.backgroundAsset
            : widget.backgroundAsset;
        final copy = _HeroCopy(
          compact: compact,
          onPrimaryTap: widget.onPrimaryTap,
          onSecondaryTap: widget.onSecondaryTap,
          exploreJobsKey: widget.exploreJobsKey,
          createAccountKey: widget.createAccountKey,
        );
        final videoSize = _videoController.value.size;
        final showVideo =
            _videoReady &&
            !_reducedMotion &&
            videoSize.width > 0 &&
            videoSize.height > 0;
        return RepaintBoundary(
          child: Container(
            width: double.infinity,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: const Color(0xFF061811),
              image: DecorationImage(
                image: AssetImage(background),
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 560 : 640),
              child: Stack(
                children: [
                  if (showVideo)
                    Positioned.fill(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 350),
                        builder: (context, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: RepaintBoundary(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: videoSize.width,
                              height: videoSize.height,
                              child: VideoPlayer(_videoController),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            const Color(0x8C061811),
                            const Color(0x50071E15),
                            const Color(0x0D061811),
                          ],
                          stops: wide ? const [0, 0.55, 1] : const [0, 0.78, 1],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, const Color(0x2D061811)],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -90,
                    left: -90,
                    child: _HeroGlow(
                      color: const Color(0xFF146C43).withValues(alpha: 0.25),
                      size: 340,
                    ),
                  ),
                  Positioned(
                    bottom: -90,
                    right: 24,
                    child: _HeroGlow(
                      color: const Color(0xFF2ECC71).withValues(alpha: 0.1),
                      size: 300,
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: PesoTokens.maxContentWidth,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 24 : 56,
                          vertical: compact ? 36 : 64,
                        ),
                        child: wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(flex: 7, child: copy),
                                  const SizedBox(width: 56),
                                  Expanded(
                                    flex: 5,
                                    child: _OpportunityPanel(
                                      bannerAsset: widget.bannerAsset,
                                      onPrimaryTap: widget.onPrimaryTap,
                                      onProgramsTap:
                                          widget.onProgramsTap ??
                                          widget.onPrimaryTap,
                                      onSecondaryTap: widget.onSecondaryTap,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  copy,
                                  const SizedBox(height: 32),
                                  _OpportunityPanel(
                                    bannerAsset: widget.bannerAsset,
                                    onPrimaryTap: widget.onPrimaryTap,
                                    onProgramsTap:
                                        widget.onProgramsTap ??
                                        widget.onPrimaryTap,
                                    onSecondaryTap: widget.onSecondaryTap,
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeroGlow extends StatelessWidget {
  const _HeroGlow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: color, blurRadius: 90, spreadRadius: 34),
          ],
        ),
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy({
    required this.compact,
    required this.onPrimaryTap,
    required this.onSecondaryTap,
    this.exploreJobsKey,
    this.createAccountKey,
  });

  final GlobalKey? exploreJobsKey;
  final GlobalKey? createAccountKey;
  final bool compact;
  final VoidCallback onPrimaryTap;
  final VoidCallback onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _LiveDot(),
              SizedBox(width: 7),
              Icon(
                Icons.location_on_outlined,
                color: Color(0xFF2ECC71),
                size: 15,
              ),
              SizedBox(width: 4),
              Flexible(
                child: Text(
                  'PESO MONTALBAN',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Your next opportunity\n'),
              TextSpan(
                text: 'starts here.',
                style: const TextStyle(color: Color(0xFF2ECC71)),
              ),
            ],
          ),
          style: PesoTokens.displayLarge.copyWith(
            color: Colors.white,
            fontSize: compact ? 34 : 44,
            height: 1.1,
            letterSpacing: -1.2,
          ),
        ),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Text(
            'Discover local jobs, build your professional profile, and take the next step in your career across Rodriguez, Rizal.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: compact ? 15 : 16,
              height: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            PulseGlow(
              child: FilledButton(
                key: exploreJobsKey,
                onPressed: onPrimaryTap,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2ECC71),
                  foregroundColor: const Color(0xFF0F291E),
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text(
                  'Explore Job Openings',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            OutlinedButton(
              key: createAccountKey,
              onPressed: onSecondaryTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.black.withValues(alpha: 0.34),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text(
                'Create an account',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const Wrap(
          spacing: 20,
          runSpacing: 10,
          children: [
            _ServiceLabel(
              icon: Icons.work_outline_rounded,
              label: 'Local opportunities',
            ),
            _ServiceLabel(
              icon: Icons.support_agent_rounded,
              label: 'Career support',
            ),
          ],
        ),
      ],
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: Color(0xFF4ADE80),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _ServiceLabel extends StatelessWidget {
  const _ServiceLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFF2ECC71), size: 17),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _OpportunityPanel extends StatelessWidget {
  const _OpportunityPanel({
    required this.bannerAsset,
    required this.onPrimaryTap,
    required this.onProgramsTap,
    required this.onSecondaryTap,
  });

  final String bannerAsset;
  final VoidCallback onPrimaryTap;
  final VoidCallback onProgramsTap;
  final VoidCallback onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0x73061811),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 820 / 312,
                  child: Image.asset(
                    bannerAsset,
                    fit: BoxFit.cover,
                    cacheWidth: 820,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  PesoLogo.animated(
                    size: PesoTokens.logoSizeHero,
                    delay: const Duration(milliseconds: 100),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'YOUR CAREER STARTS HERE',
                          style: TextStyle(
                            color: Color(0xFF2ECC71),
                            fontSize: 10,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'A clearer path\nto your next step.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.work_outline_rounded,
                      label: 'Find Jobs',
                      color: const Color(0xE6146C43),
                      onTap: onPrimaryTap,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.school_outlined,
                      label: 'Programs',
                      color: const Color(0xE60F766E),
                      onTap: onProgramsTap,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.person_add_alt_1_outlined,
                      label: 'Get Started',
                      color: const Color(0xE6006D37),
                      onTap: onSecondaryTap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _OpportunityRow(
                title: 'Browse available job listings',
                subtitle: 'Verified Montalban & Rizal openings',
                onTap: onPrimaryTap,
              ),
              const SizedBox(height: 8),
              _OpportunityRow(
                title: 'Build NSRP Form 1 & Resume',
                subtitle: 'Save your profile once for faster matching',
                onTap: onSecondaryTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: Colors.white, size: 18),
              ),
              const SizedBox(height: 7),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpportunityRow extends StatelessWidget {
  const _OpportunityRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.white.withValues(alpha: 0.8),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
