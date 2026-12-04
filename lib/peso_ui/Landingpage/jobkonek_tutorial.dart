import 'package:flutter/material.dart';

import '../Reusable_Designs/reusable_ui.dart';
import '../Reusable_Designs/peso_theme.dart';

class JobKonekTutorial extends StatefulWidget {
  const JobKonekTutorial({
    super.key,
    required this.onExploreJobs,
    this.onCreateAccount,
    this.onSignIn,
    this.headingKey,
  });

  final VoidCallback onExploreJobs;
  final VoidCallback? onCreateAccount;
  final VoidCallback? onSignIn;
  final GlobalKey? headingKey;

  @override
  State<JobKonekTutorial> createState() => _JobKonekTutorialState();
}

class _JobKonekTutorialState extends State<JobKonekTutorial> {
  static const _steps =
      <({
        String title,
        String summary,
        IconData icon,
        String screenshot,
        String caption,
        List<String> actions,
        String tip,
        String metadata,
        String actionLabel,
      })>[
        (
          title: 'Create your account',
          summary:
              'Register with your own details and verify your email to get started.',
          icon: Icons.person_add_alt_1_rounded,
          screenshot: 'lib/assets/jobkonek_guide_account.jpg',
          caption:
              'The JobKonek account form. Enter your own accurate information.',
          actions: <String>[
            'Choose Create an account and enter your real name, contact details, barangay, and address.',
            'Use an email address you can access, then follow the verification link.',
            'Sign in after verification to open your jobseeker account.',
          ],
          tip:
              'Use your own information and an email you can verify. Contact PESO if you need help with an existing account.',
          metadata: 'Free account | Email verification',
          actionLabel: 'Create account',
        ),
        (
          title: 'Complete your resume & NSRP',
          summary:
              'Build your resume and complete NSRP Form 1 using your saved account details.',
          icon: Icons.description_outlined,
          screenshot: 'lib/assets/jobkonek_guide_nsrp.jpg',
          caption:
              'NSRP Form 1 editor. Your signed-in account supplies your saved details.',
          actions: <String>[
            'Sign in, open Account, then choose Resume and NSRP Form 1.',
            'Create or upload your resume. The editor starts with your saved name and contact details; review and complete your own information.',
            'Complete NSRP Form 1, check the required fields, and save. Both editors autosave an encrypted draft as you work and retry syncing when you are back online.',
          ],
          tip:
              'Your personal details stay in your signed-in account. This public guide does not show real applicant data. Only enter information that is yours.',
          metadata: 'Encrypted draft autosave',
          actionLabel: 'Sign in & edit',
        ),
        (
          title: 'Find a suitable job',
          summary:
              'Search current vacancies and review each listing before applying.',
          icon: Icons.work_outline_rounded,
          screenshot: 'lib/assets/jobkonek_guide_jobs.jpg',
          caption:
              'Public job listings with search and category filters. Vacancies may change.',
          actions: <String>[
            'Search by role or employer, then narrow the results with the available filters.',
            'Review qualifications, location, schedule, and the employer\'s application instructions.',
            'Check Walk-in, Local Recruitment Activity, SEAP, or GIP categories when relevant.',
          ],
          tip:
              'A match or compatibility score is guidance only; it does not guarantee eligibility, referral, interview, or hiring.',
          metadata: 'PESO-published opportunities',
          actionLabel: 'Explore jobs',
        ),
        (
          title: 'Apply & track progress',
          summary:
              'Submit accurate information and follow your application status in Outcomes.',
          icon: Icons.task_alt_rounded,
          screenshot: 'lib/assets/jobkonek_guide_outcomes.jpg',
          caption:
              'Outcomes screen from a sample demo. Your account shows your own applications.',
          actions: <String>[
            'Open an eligible vacancy and read its application instructions.',
            'Answer screening questions truthfully and review your details before submitting.',
            'Sign in and open Outcomes to check your status and any next steps.',
          ],
          tip:
              'Submitting an application does not guarantee an interview or a job offer. Follow separate walk-in or employer instructions shown on the listing.',
          metadata: 'Your private Outcomes page',
          actionLabel: 'Sign in to apply',
        ),
      ];

  int? _expandedStepIndex;
  final Set<int> _hoveredSteps = <int>{};
  static const _animationDuration = Duration(milliseconds: 240);

  VoidCallback? _actionForStep(int index) => switch (index) {
    0 => widget.onCreateAccount,
    1 || 3 => widget.onSignIn,
    2 => widget.onExploreJobs,
    _ => null,
  };

  void _runStepAction(int index) {
    _actionForStep(index)?.call();
  }

  void _toggleStep(int index) {
    setState(() {
      _expandedStepIndex = _expandedStepIndex == index ? null : index;
    });
  }

  void _setHovered(int index, bool hovered) {
    if (_hoveredSteps.contains(index) == hovered) return;
    setState(() {
      if (hovered) {
        _hoveredSteps.add(index);
      } else {
        _hoveredSteps.remove(index);
      }
    });
  }

  Widget _screenshotPreview(
    int index, {
    required String keySuffix,
    required bool compact,
  }) {
    final step = _steps[index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              step.screenshot,
              key: ValueKey<String>('jobkonek-tutorial-screenshot-$keySuffix'),
              fit: BoxFit.cover,
              semanticLabel: step.caption,
              errorBuilder: (context, _, _) => ColoredBox(
                color: context.pesoRaisedSurface,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(PesoTokens.spacingSM),
                    child: Text(
                      'Preview unavailable',
                      textAlign: TextAlign.center,
                      style: PesoTokens.bodySmall.copyWith(
                        color: context.pesoTextSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                width: compact ? 28 : 32,
                height: compact ? 28 : 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.pesoAccent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Text(
                  '${index + 1}',
                  style: PesoTokens.labelMedium.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                key: Key(
                  index == 0
                      ? 'jobkonek-tutorial-enlarge'
                      : 'jobkonek-tutorial-enlarge-$index',
                ),
                tooltip: 'View larger screenshot: ${step.title}',
                onPressed: () =>
                    _showLargeScreenshot(step.screenshot, step.caption),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.94),
                  foregroundColor: PesoTokens.brandGreenDark,
                ),
                icon: const Icon(Icons.zoom_in_rounded, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLargeScreenshot(String screenshot, String caption) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final size = MediaQuery.sizeOf(dialogContext);
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        caption,
                        style: PesoTokens.bodyMedium.copyWith(
                          color: dialogContext.pesoTextPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close screen preview',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: PesoTokens.spacingSM),
                SizedBox(
                  width: size.width * 0.78,
                  height: size.height * 0.67,
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Image.asset(
                      screenshot,
                      fit: BoxFit.contain,
                      semanticLabel: caption,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showQuickWalkthrough() async {
    var stepIndex = 0;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final step = _steps[stepIndex];
          final compact = MediaQuery.sizeOf(dialogContext).width < 560;
          final maxHeight = MediaQuery.sizeOf(dialogContext).height * 0.88;
          return Dialog(
            insetPadding: EdgeInsets.all(compact ? 12 : 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 720, maxHeight: maxHeight),
              child: Padding(
                padding: EdgeInsets.all(compact ? 16 : 24),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Quick walkthrough',
                            style: PesoTokens.headlineSmall.copyWith(
                              color: dialogContext.pesoTextPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close walkthrough',
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: PesoTokens.spacingSM),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (stepIndex + 1) / _steps.length,
                        minHeight: 6,
                        backgroundColor: dialogContext.pesoSoftGreen,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          dialogContext.pesoAccent,
                        ),
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingSM),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'STEP ${stepIndex + 1} OF ${_steps.length}',
                        style: PesoTokens.labelMedium.copyWith(
                          color: dialogContext.pesoTextMuted,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingMD),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _screenshotPreview(
                              stepIndex,
                              keySuffix: 'walkthrough-$stepIndex',
                              compact: compact,
                            ),
                            const SizedBox(height: PesoTokens.spacingLG),
                            Text(
                              step.title,
                              style: PesoTokens.headlineSmall.copyWith(
                                color: dialogContext.pesoTextPrimary,
                              ),
                            ),
                            const SizedBox(height: PesoTokens.spacingSM),
                            Text(
                              step.summary,
                              style: PesoTokens.bodyMedium.copyWith(
                                color: dialogContext.pesoTextSecondary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: PesoTokens.spacingLG),
                            for (var index = 0;
                                index < step.actions.length;
                                index++)
                              _instructionRow(
                                context: dialogContext,
                                index: index,
                                text: step.actions[index],
                                compact: compact,
                              ),
                            const SizedBox(height: PesoTokens.spacingSM),
                            _tipBox(dialogContext, step.tip),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingMD),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: PesoTokens.spacingSM,
                      runSpacing: PesoTokens.spacingSM,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('jobkonek-tutorial-dialog-previous'),
                          onPressed: stepIndex == 0
                              ? null
                              : () => setDialogState(() => stepIndex--),
                          icon: const Icon(Icons.arrow_back_rounded),
                          label: const Text('Previous'),
                        ),
                        FilledButton.icon(
                          key: const Key('jobkonek-tutorial-dialog-next'),
                          onPressed: () {
                            if (stepIndex < _steps.length - 1) {
                              setDialogState(() => stepIndex++);
                            } else {
                              Navigator.of(dialogContext).pop();
                            }
                          },
                          icon: Icon(
                            stepIndex == _steps.length - 1
                                ? Icons.check_rounded
                                : Icons.arrow_forward_rounded,
                          ),
                          label: Text(
                            stepIndex == _steps.length - 1
                                ? 'Finish'
                                : 'Next step',
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _actionForStep(stepIndex) == null
                              ? null
                              : () {
                                  Navigator.of(dialogContext).pop();
                                  _runStepAction(stepIndex);
                                },
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: Text(step.actionLabel),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _instructionRow({
    required BuildContext context,
    required int index,
    required String text,
    required bool compact,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: PesoTokens.spacingSM),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: compact ? 22 : 26,
            height: compact ? 22 : 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.pesoSoftGreen,
              shape: BoxShape.circle,
            ),
            child: Text(
              '${index + 1}',
              style: PesoTokens.labelMedium.copyWith(
                color: context.pesoAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: PesoTokens.spacingSM),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: (compact ? PesoTokens.bodySmall : PesoTokens.bodyMedium)
                    .copyWith(
                      color: context.pesoTextPrimary,
                      height: 1.4,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tipBox(BuildContext context, String tip) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PesoTokens.spacingMD),
      decoration: BoxDecoration(
        color: context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
      ),
      child: Text(
        'TIP  $tip',
        style: PesoTokens.bodySmall.copyWith(
          color: context.pesoTextSecondary,
          height: 1.45,
        ),
      ),
    );
  }

  Widget _stepActionButton(int index, {required bool compact}) {
    final callback = _actionForStep(index);
    return FilledButton.tonalIcon(
      key: Key('jobkonek-tutorial-action-$index'),
      onPressed: callback,
      style: FilledButton.styleFrom(
        minimumSize: Size(0, compact ? 34 : 38),
        padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(
        switch (index) {
          0 => Icons.person_add_alt_1_rounded,
          1 || 3 => Icons.login_rounded,
          _ => Icons.work_outline_rounded,
        },
        size: compact ? 15 : 17,
      ),
      label: Text(
        _steps[index].actionLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: PesoTokens.labelSmall.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _stepCard(int index, {required bool compact}) {
    final step = _steps[index];
    final isExpanded = _expandedStepIndex == index;
    final isHovered = _hoveredSteps.contains(index);
    final accent = context.pesoAccent;
    final radius = BorderRadius.circular(PesoTokens.radiusContainer);
    final animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _animationDuration;

    return MouseRegion(
      onEnter: (_) => _setHovered(index, true),
      onExit: (_) => _setHovered(index, false),
      child: AnimatedContainer(
        duration: animationDuration,
        decoration: BoxDecoration(
          color: context.pesoSurface,
          borderRadius: radius,
          border: Border.all(
            color: isHovered || isExpanded ? accent : context.pesoBorder,
            width: isHovered || isExpanded ? 1.5 : 1,
          ),
          boxShadow: isHovered || isExpanded
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: context.isPesoDark ? 0.22 : 0.12),
                    blurRadius: isHovered ? 20 : 14,
                    spreadRadius: 1,
                    offset: const Offset(0, 5),
                  ),
                ]
              : const [],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: Key('jobkonek-step-card-$index'),
              onTap: () => _toggleStep(index),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.all(compact ? 8 : 12),
                    child: _screenshotPreview(
                      index,
                      keySuffix: '$index',
                      compact: compact,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 10 : 16,
                      compact ? 2 : 4,
                      compact ? 10 : 16,
                      compact ? 8 : 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: compact ? 28 : 36,
                              height: compact ? 28 : 36,
                              decoration: BoxDecoration(
                                color: context.pesoSoftGreen,
                                borderRadius: BorderRadius.circular(
                                  PesoTokens.radiusSM,
                                ),
                              ),
                              child: Icon(
                                step.icon,
                                color: accent,
                                size: compact ? 17 : 21,
                              ),
                            ),
                            SizedBox(width: compact ? 7 : 10),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  step.title,
                                  style: (compact
                                          ? PesoTokens.labelLarge
                                          : PesoTokens.bodyMedium)
                                      .copyWith(
                                        fontSize: compact ? 14 : 18,
                                        color: context.pesoTextPrimary,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: compact ? 6 : 10),
                        Text(
                          step.summary,
                          maxLines: compact ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: (compact
                                  ? PesoTokens.bodySmall
                                  : PesoTokens.bodyMedium)
                              .copyWith(
                                color: context.pesoTextSecondary,
                                height: 1.4,
                              ),
                        ),
                        SizedBox(height: compact ? 8 : 12),
                        Divider(height: 1, color: context.pesoBorder),
                        SizedBox(height: compact ? 4 : 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                step.metadata,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: PesoTokens.labelSmall.copyWith(
                                  color: context.pesoTextMuted,
                                  height: 1.25,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              key: Key('jobkonek-tutorial-tips-$index'),
                              onPressed: () => _toggleStep(index),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 4 : 8,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: AnimatedRotation(
                                turns: isExpanded ? 0.5 : 0,
                                duration: animationDuration,
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: compact ? 16 : 18,
                                  color: accent,
                                ),
                              ),
                              label: Text(
                                isExpanded ? 'Close' : 'Tips',
                                style: PesoTokens.labelSmall.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        AnimatedSize(
                          duration: animationDuration,
                          curve: Curves.easeInOut,
                          alignment: Alignment.topCenter,
                          child: isExpanded
                              ? Padding(
                                  padding: EdgeInsets.only(
                                    top: compact ? 6 : 10,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Divider(
                                        height: 1,
                                        color: context.pesoBorder,
                                      ),
                                      SizedBox(height: compact ? 8 : 12),
                                      Text(
                                        'What to do',
                                        style: PesoTokens.labelMedium.copyWith(
                                          color: context.pesoTextPrimary,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      SizedBox(height: compact ? 7 : 10),
                                      for (var actionIndex = 0;
                                          actionIndex < step.actions.length;
                                          actionIndex++)
                                        _instructionRow(
                                          context: context,
                                          index: actionIndex,
                                          text: step.actions[actionIndex],
                                          compact: compact,
                                        ),
                                      SizedBox(height: compact ? 4 : 8),
                                      _tipBox(context, step.tip),
                                      SizedBox(height: compact ? 8 : 12),
                                      SizedBox(
                                        width: double.infinity,
                                        child: _stepActionButton(
                                          index,
                                          compact: compact,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: context.pesoSoftGreen,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            '4 SIMPLE STEPS | PESO MONTALBAN',
            style: PesoTokens.labelSmall.copyWith(
              color: context.pesoAccent,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
        ),
        const SizedBox(height: PesoTokens.spacingMD),
        Text(
          'How JobKonek Works',
          key: widget.headingKey,
          style: (compact ? PesoTokens.headlineMedium : PesoTokens.headlineLarge)
              .copyWith(
                color: context.pesoTextPrimary,
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'Create your account, prepare your documents, find a job, and track your application.',
          style: PesoTokens.bodyMedium.copyWith(
            color: context.pesoTextSecondary,
            height: 1.45,
          ),
        ),
      ],
    );

    final quickWalkthrough = FilledButton.icon(
      key: const Key('jobkonek-tutorial-quick-walkthrough'),
      onPressed: _showQuickWalkthrough,
      icon: const Icon(Icons.play_circle_outline_rounded),
      label: const Text('Quick walkthrough'),
      style: FilledButton.styleFrom(
        backgroundColor: context.pesoAccent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );

    return Container(
      key: const Key('jobkonek-how-it-works'),
      width: double.infinity,
      color: context.pesoPageSurface,
      padding: EdgeInsets.symmetric(
        vertical: compact ? PesoTokens.spacing2XL : PesoTokens.spacing4XL,
        horizontal: compact ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (compact)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: PesoTokens.spacingMD),
                    Align(
                      alignment: Alignment.centerRight,
                      child: quickWalkthrough,
                    ),
                  ],
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: PesoTokens.spacingLG),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: quickWalkthrough,
                    ),
                  ],
                ),
              SizedBox(height: compact ? PesoTokens.spacingLG : PesoTokens.spacing2XL),
              LayoutBuilder(
                builder: (context, constraints) {
                  final gap = compact ? 10.0 : 18.0;
                  final cardWidth = (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var index = 0; index < _steps.length; index++)
                        SizedBox(
                          width: cardWidth,
                          child: _stepCard(index, compact: compact),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
