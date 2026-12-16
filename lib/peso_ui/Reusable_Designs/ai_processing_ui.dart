import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../peso_services/app_toast.dart';

import '../../peso_logic/peso_ai_engine.dart';
import '../../peso_logic/onboarding_ai_evidence.dart';
import '../../peso_models/profile_artifact.dart';
import '../../peso_services/auth_service.dart';
import '../../peso_services/onboarding_draft_sync.dart';
import '../../peso_services/applicant_draft_service.dart';
import '../../peso_services/profile_artifact_service.dart';
import '../../peso_services/workspace_mode_navigation.dart';
import '../User/user_ui.dart';
import 'design_tokens.dart';
import 'peso_components.dart';
import 'peso_theme.dart';

typedef OnboardingSourceSaver = Future<void> Function({
  Map<String, dynamic>? resumeData,
  Map<String, dynamic>? pesoFormData,
  String? onboardingText,
});

typedef OnboardingExtractor = Future<Map<String, dynamic>> Function({
  required List<ProfileArtifactInput> artifacts,
  String? rawText,
  bool persist,
});

/// Injectable task-specific dependencies; widget tests never access auth or
/// network services. The production pathway keeps the existing API calls.
class AIProcessingServices {
  const AIProcessingServices({
    required this.saveSources,
    required this.saveDocuments,
    required this.extractProfile,
  });

  final OnboardingSourceSaver saveSources;
  final Future<ProfileArtifactSaveResult> Function(List<ProfileArtifactInput>)
  saveDocuments;
  final OnboardingExtractor extractProfile;

  factory AIProcessingServices.live() => AIProcessingServices(
    saveSources: AuthService.saveOnboardingData,
    saveDocuments: ProfileArtifactService.saveArtifacts,
    // The hosted ChatGPT profile job writes verified extraction metadata.
    // Do not duplicate that write via the legacy PATCH endpoint.
    extractProfile: PesoAIEngine.generateProfile,
  );
}

class AIProcessingOutcome {
  const AIProcessingOutcome({
    required this.aiProfile,
    required this.extractionUnavailable,
    required this.sourceSaved,
    required this.warnings,
  });
  final Map<String, dynamic>? aiProfile;
  final bool extractionUnavailable;
  final bool sourceSaved;
  final List<String> warnings;
}

class AIProcessingScreen extends StatefulWidget {
  final List<ProfileArtifactInput> artifacts;
  final AIProcessingServices? services;
  final Widget Function(BuildContext, AIProcessingOutcome)? profilePageBuilder;
  final String? rawTextData;
  final Map<String, dynamic> resumeData;
  final Map<String, dynamic> pesoFormData;
  final bool profileProcessingConsented;

  const AIProcessingScreen({
    super.key,
    this.artifacts = const <ProfileArtifactInput>[],
    this.rawTextData,
    this.resumeData = const <String, dynamic>{},
    this.pesoFormData = const <String, dynamic>{},
    this.profileProcessingConsented = false,
    this.services,
    this.profilePageBuilder,
  });

  @override
  State<AIProcessingScreen> createState() => _AIProcessingScreenState();
}

class _AIProcessingScreenState extends State<AIProcessingScreen>
    with TickerProviderStateMixin {
  late AnimationController _progressController;
  late AnimationController _pulseController;
  late AnimationController _orbitController;
  Timer? _thoughtTimer;
  bool _isFinishing = false;
  String? _errorMessage;

  int _readingStepIndex = 0;
  String? _scanMessage;

  /// Display-only: which step of _processData is running (0 forms,
  /// 1 documents, 2 hosted profile scan, 3 opening the dashboard).
  int _stage = 0;

  final List<String> _readingSteps = const [
    'Preparing your profile data...',
    'Saving your resume and NSRP details...',
    'Saving your documents securely...',
    'Sending the saved document references to the ChatGPT worker...',
    'ChatGPT is reading each resume and NSRP page...',
    'Preparing supported profile fields for Go Mini-AI...',
    'Preparing your profile details...',
    'Finishing your profile details...',
    'Your resume details are ready.',
  ];

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();

    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 65),
    );

    _processData();
  }

  void _startThoughtCycle() {
    _thoughtTimer?.cancel();
    _thoughtTimer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (!mounted || _readingStepIndex >= _readingSteps.length - 1) return;
      setState(() {
        _readingStepIndex =
            (_readingStepIndex + 1) % (_readingSteps.length - 1);
      });
    });
  }

  Future<void> _processData() async {
    try {
      _progressController.forward(from: 0);
      _startThoughtCycle();

      // Persist React's structured source data first so a temporary local
      // reader failure cannot make a completed resume or NSRP form disappear.
      final services = widget.services ?? AIProcessingServices.live();
      final persistenceWarnings = <String>[];
      var sourceSaved = false;
      var sourceConfirmedOnServer = false;
      try {
        await services.saveSources(
          resumeData: widget.resumeData,
          pesoFormData: widget.pesoFormData,
          onboardingText: widget.rawTextData,
        );
        sourceSaved = true;
        sourceConfirmedOnServer = true;
      } on OnboardingDraftQueuedException {
        sourceSaved = true;
        persistenceWarnings.add(
          'Your form is encrypted on this device and will sync when the connection returns.',
        );
      } on OnboardingDraftConflictException {
        persistenceWarnings.add(
          'Another device changed these form fields. Your local draft is preserved for review.',
        );
      } catch (error) {
        persistenceWarnings.add(
          'Form data could not be saved. Check your connection and save again.',
        );
        debugPrint('[PROFILE] Source save unavailable (${error.runtimeType}).');
      }

      if (mounted) setState(() => _stage = 1);

      // PDFs/images are stored privately in MongoDB GridFS through the PESO API.
      // Private document bytes must be stored before the hosted profile scan.
      final extractionArtifacts = List<ProfileArtifactInput>.of(
        widget.artifacts,
      );
      var documentsSaved = extractionArtifacts.isEmpty;
      try {
        final artifactResult = await services.saveDocuments(
          extractionArtifacts,
        );
        persistenceWarnings.addAll(artifactResult.warnings);
        documentsSaved =
            artifactResult.warnings.isEmpty &&
            artifactResult.records.length == extractionArtifacts.length &&
            artifactResult.records.every(
              (record) => record['id']?.toString().trim().isNotEmpty ?? false,
            );
        if (documentsSaved) {
          for (var index = 0; index < extractionArtifacts.length; index++) {
            final artifactId =
                artifactResult.records[index]['id']?.toString().trim() ?? '';
            extractionArtifacts[index] = extractionArtifacts[index]
                .withStoredArtifactId(artifactId);
          }
        } else if (extractionArtifacts.isNotEmpty) {
          persistenceWarnings.add(
            'One or more documents did not receive a usable server artifact ID. The profile scan is paused until the upload can be retried.',
          );
        }
      } catch (error) {
        persistenceWarnings.add(
          'Document files could not be saved. Please retry their upload.',
        );
        debugPrint(
          '[PROFILE] Document save unavailable (${error.runtimeType}).',
        );
      }

      // Remove encrypted resume/NSRP backups only after the server has
      // confirmed both the source record and all attached documents.
      if (sourceConfirmedOnServer &&
          documentsSaved &&
          widget.services == null &&
          Firebase.apps.isNotEmpty) {
        final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
        if (uid.isNotEmpty) {
          try {
            await ApplicantDraftService.clear(uid, 'resume');
            await ApplicantDraftService.clear(uid, 'nsrp');
          } catch (_) {
            // A storage cleanup failure does not invalidate persisted source.
          }
        }
      }

      if (mounted) setState(() => _stage = 2);

      // Always keep completed source forms. A failed hosted extraction must never
      // strand a registered account or create an empty/fabricated AI profile.
      // Only explicitly job-relevant, non-identifier fields are sent as text.
      final safeEvidence = widget.profileProcessingConsented
          ? buildOnboardingAiEvidence(
              resumeData: widget.resumeData,
              pesoFormData: widget.pesoFormData,
              onboardingText: widget.rawTextData,
            )
          : '';
      Map<String, dynamic>? finalAiData;
      var extractionUnavailable = false;
      if (widget.profileProcessingConsented) {
        try {
          if (!sourceSaved || !documentsSaved) {
            throw StateError(
              'Source input or documents must be saved before hosted extraction.',
            );
          }
          final extracted = widget.services == null
              ? await PesoAIEngine.generateProfile(
                  processingConsent: widget.profileProcessingConsented,
                  artifacts: extractionArtifacts,
                  rawText: safeEvidence,
                  onProgress: (message) {
                    if (mounted) setState(() => _scanMessage = message);
                  },
                )
              : await services.extractProfile(
                  artifacts: extractionArtifacts,
                  rawText: safeEvidence,
                  persist: true,
                );
          if (extracted.isEmpty) {
            throw const FormatException('No verified extraction available');
          }
          // The authenticated extraction route persisted this result and its
          // source-verification metadata atomically before responding.
          finalAiData = extracted;
          debugPrint('[PESO AI] Profile extraction completed.');
        } catch (error) {
          extractionUnavailable = true;
          debugPrint(
            '[PESO AI] Extraction unavailable (${error.runtimeType}); continuing with source forms.',
          );
        }
      }

      _thoughtTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _readingStepIndex = _readingSteps.length - 1;
        _scanMessage = extractionUnavailable
            ? 'Documents saved. Check your scan in your profile.'
            : null;
        _stage = 3;
      });
      _progressController.duration = const Duration(milliseconds: 450);
      await _progressController.forward(from: _progressController.value);
      if (!mounted) return;
      setState(() => _isFinishing = true);
      final outcome = AIProcessingOutcome(
        aiProfile: finalAiData,
        extractionUnavailable: extractionUnavailable,
        sourceSaved: sourceSaved,
        warnings: List<String>.unmodifiable(persistenceWarnings),
      );
      final navigator = Navigator.of(context);
      final noticeOverlay = Overlay.of(context, rootOverlay: true);
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              widget.profilePageBuilder?.call(context, outcome) ??
              UserProfile(
                newRegistration: true,
                aiProfileData: finalAiData,
                initialResumeData: widget.resumeData,
                initialPesoFormData: widget.pesoFormData,
                initialOnboardingText: widget.rawTextData,
                retryArtifacts: extractionArtifacts,
                aiExtractionUnavailable: extractionUnavailable,
                onboardingSourcesSaved: sourceSaved,
                onSwitchToAdmin: () => replaceWithAdminWorkspace(navigator),
              ),
          transitionDuration: const Duration(milliseconds: 520),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeInOut,
                ),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.97, end: 1).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
                  child: child,
                ),
              ),
        ),
      );

      if (extractionUnavailable ||
          persistenceWarnings.isNotEmpty ||
          !widget.profileProcessingConsented) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          AppToast.showInOverlay(
            noticeOverlay,
            !sourceSaved
                ? 'Your form is available on this screen, but saving it failed. Please retry saving after your connection recovers.'
                : !widget.profileProcessingConsented
                ? 'Your forms and documents are saved. AI reading was skipped because you did not consent. You can request it later from your profile.'
                : extractionUnavailable
                ? 'Your source forms are saved. Resume details could not be read; you can continue using your profile and try again later.'
                : 'Your profile is ready, but some documents or details need to be saved again.',
            kind: !widget.profileProcessingConsented && sourceSaved
                ? AppToastKind.info
                : AppToastKind.warning,
            duration: const Duration(seconds: 10),
          );
        });
      }
    } catch (error) {
      _thoughtTimer?.cancel();
      debugPrint(
        '[PESO AI] Unexpected onboarding UI failure (${error.runtimeType}).',
      );
      if (!mounted) return;
      _progressController.stop();
      setState(() {
        _errorMessage = 'The profile could not be generated right now. Please check your connection and try again.';
      });
      AppToast.error(
        context,
        'Your profile could not be generated right now. Check your connection and try again.',
        duration: const Duration(seconds: 8),
      );
    }
  }

  @override
  void dispose() {
    _thoughtTimer?.cancel();
    _progressController.dispose();
    _pulseController.dispose();
    _orbitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 600;
    final accent = context.pesoAccent;
    final failed = _errorMessage != null;
    final steps = <String>[
      'Saving your forms',
      'Saving your documents',
      widget.profileProcessingConsented
          ? 'Reading your resume and NSRP details'
          : 'Skipping AI reading (not consented)',
      'Opening your dashboard',
    ];

    Widget stepRow(int index) {
      final done = _isFinishing || index < _stage;
      final active = !failed && !done && index == _stage;
      final color = done
          ? PesoToneColors.of(context, PesoTone.success).foreground
          : active
          ? accent
          : context.pesoTextMuted;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: active
                  ? Padding(
                      padding: const EdgeInsets.all(3),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: accent,
                      ),
                    )
                  : Icon(
                      done
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 22,
                      color: color,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                steps[index],
                style: PesoType.label(context).copyWith(
                  color: done || active
                      ? context.pesoTextPrimary
                      : context.pesoTextMuted,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: context.pesoPageSurface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 16 : 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: EdgeInsets.all(compact ? 24 : 40),
                decoration: BoxDecoration(
                  color: context.pesoSurface,
                  borderRadius: BorderRadius.circular(PesoTokens.radiusXL),
                  border: Border.all(color: context.pesoBorder),
                  boxShadow: context.isPesoDark ? null : PesoTokens.shadowMD,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AIAbsorbingOrb(
                      pulseAnimation: _pulseController,
                      orbitAnimation: _orbitController,
                      primary: accent,
                      compact: compact,
                    ),
                    SizedBox(height: compact ? 20 : 24),
                    Text(
                      failed
                          ? 'We hit a connection snag'
                          : _isFinishing
                          ? 'Welcome to JobKonek!'
                          : 'Preparing your resume details',
                      textAlign: TextAlign.center,
                      style: PesoType.pageTitle(context, compact: compact),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      failed
                          ? 'Please check your connection and try again.'
                          : _isFinishing
                          ? 'Your account is ready. Choose your preferred language and explore opportunities.'
                          : 'Turning your submitted details into a clearer picture of your skills and experience.',
                      textAlign: TextAlign.center,
                      style: PesoType.body(context),
                    ),
                    const SizedBox(height: 24),
                    // Time-based bar: it shows that work is happening, not a
                    // measured percentage, so no number is printed next to it.
                    AnimatedBuilder(
                      animation: _progressController,
                      builder: (context, child) => ClipRRect(
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusFull,
                        ),
                        child: LinearProgressIndicator(
                          value: _isFinishing
                              ? 1.0
                              : (_progressController.value * 0.92)
                                    .clamp(0.0, 0.92)
                                    .toDouble(),
                          minHeight: 8,
                          backgroundColor: context.pesoSoftGreen,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            failed
                                ? PesoToneColors.of(
                                    context,
                                    PesoTone.danger,
                                  ).foreground
                                : accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (var i = 0; i < steps.length; i++) stepRow(i),
                    const SizedBox(height: 16),
                    if (failed)
                      PesoNotice(tone: PesoTone.danger, message: _errorMessage!)
                    else
                      SizedBox(
                        height: 44,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: Text(
                            !widget.profileProcessingConsented && _stage >= 2
                                ? 'Your forms stay in your account; no document data is sent for AI reading.'
                                : _scanMessage ?? _readingSteps[_readingStepIndex],
                            key: ValueKey<int>(_readingStepIndex),
                            textAlign: TextAlign.center,
                            style: PesoType.caption(context)
                                .copyWith(fontSize: 13.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated AI mark: a pulsing brand-green core with orbiting particles.
class AIAbsorbingOrb extends StatelessWidget {
  final Animation<double> pulseAnimation;
  final Animation<double> orbitAnimation;
  final Color primary;
  final bool compact;

  const AIAbsorbingOrb({
    super.key,
    required this.pulseAnimation,
    required this.orbitAnimation,
    required this.primary,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final dimension = compact ? 128.0 : 148.0;
    final ring = context.pesoBorder;
    return SizedBox(
      key: const ValueKey<String>('ai-absorbing-orb'),
      width: dimension,
      height: dimension,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: dimension * 0.9,
            height: dimension * 0.9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.pesoSoftGreen.withValues(alpha: 0.5),
              border: Border.all(color: ring),
            ),
          ),
          RotationTransition(
            key: const ValueKey<String>('ai-orbiting-particles'),
            turns: orbitAnimation,
            child: SizedBox(
              width: dimension * 0.88,
              height: dimension * 0.88,
              child: const Stack(
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: _OrbParticle(
                      color: PesoTokens.brandGreenBright,
                      size: 9,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _OrbParticle(color: PesoTokens.accentGold, size: 7),
                  ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: _OrbParticle(color: PesoTokens.brandGreen, size: 6),
                  ),
                ],
              ),
            ),
          ),
          AnimatedBuilder(
            animation: pulseAnimation,
            builder: (context, child) {
              final t = pulseAnimation.value;
              return Transform.scale(
                scale: 0.96 + t * 0.06,
                child: Container(
                  width: dimension * 0.52,
                  height: dimension * 0.52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [primary, PesoTokens.brandGreenDeep],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.18 + t * 0.14),
                        blurRadius: 18 + t * 12,
                        spreadRadius: 1 + t * 3,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.psychology_alt_rounded,
                    color: PesoTokens.textOnGreen,
                    size: compact ? 34 : 40,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _OrbParticle extends StatelessWidget {
  final Color color;
  final double size;

  const _OrbParticle({required this.color, required this.size});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
