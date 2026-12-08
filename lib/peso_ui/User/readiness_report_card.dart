import 'package:flutter/material.dart';

import '../Reusable_Designs/peso_theme.dart';
import 'qualification_decision_panel.dart';

class _ReadinessTag extends StatelessWidget {
  const _ReadinessTag({
    required this.label,
    required this.background,
    required this.border,
    this.icon,
  });

  final String label;
  final Color background;
  final Color border;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = context.isPesoDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: dark ? context.pesoRaisedSurface : background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dark ? context.pesoBorder : border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: context.pesoAccent),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: dark ? context.pesoTextPrimary : const Color(0xFF3B5E4E),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Visible only while the authenticated trained-model request is in flight.
/// This indeterminate indicator never invents a percentage or a decision.
class JobMatchProgressOverlay extends StatelessWidget {
  const JobMatchProgressOverlay({super.key, required this.jobTitle});

  final String jobTitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        const Positioned.fill(
          child: ModalBarrier(color: Color(0xA6000000), dismissible: false),
        ),
        Positioned.fill(
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 450),
                  child: Material(
                    color: context.pesoSurface,
                    elevation: 20,
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: const EdgeInsets.all(26),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 31,
                            color: colors.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'PESO Mini-AI is checking your qualifications',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            jobTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Row(
                            children: [
                              SizedBox(
                                width: 36,
                                height: 36,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: colors.primary,
                                  semanticsLabel: 'Evaluating qualifications',
                                ),
                              ),
                              SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  'Comparing your saved qualifications with the requirements of this specific role...',
                                  style: TextStyle(
                                    height: 1.4,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'This is guidance only, not an automatic hiring decision. You can still send your application to PESO.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A supportive, transparent, non-disqualifying career-readiness report.
class ReadinessReportCard extends StatefulWidget {
  const ReadinessReportCard({
    super.key,
    required this.data,
    this.onSubmitApplication,
    this.onEditQualifications,
    this.onEditPersonalInfo,
    this.onRecheck,
    this.onAnswerAppeal,
    this.appealBusy = false,
    this.submitting = false,
  });

  final Map<String, dynamic> data;
  final VoidCallback? onSubmitApplication;
  final VoidCallback? onEditQualifications;
  final VoidCallback? onEditPersonalInfo;
  final VoidCallback? onRecheck;

  /// Opens the 10 MRQ questions as an appeal when the match is below 50%.
  final VoidCallback? onAnswerAppeal;
  final bool appealBusy;
  final bool submitting;

  @override
  State<ReadinessReportCard> createState() => _ReadinessReportCardState();
}

class _ReadinessReportCardState extends State<ReadinessReportCard> {
  final GlobalKey _submitTarget = GlobalKey();
  bool _detailsExpanded = false;

  Map<String, dynamic> get data => widget.data;
  VoidCallback? get onSubmitApplication => widget.onSubmitApplication;
  VoidCallback? get onEditQualifications => widget.onEditQualifications;
  VoidCallback? get onEditPersonalInfo => widget.onEditPersonalInfo;
  VoidCallback? get onRecheck => widget.onRecheck;
  bool get submitting => widget.submitting;

  bool get _isDark => context.isPesoDark;

  Color _surface(Color light) => _isDark ? context.pesoSurface : light;

  Color _panel(Color light) => _isDark ? context.pesoRaisedSurface : light;

  Color _border(Color light) => _isDark ? context.pesoBorder : light;

  Color _textPrimary(Color light) => _isDark ? context.pesoTextPrimary : light;

  Color _textSecondary(Color light) =>
      _isDark ? context.pesoTextSecondary : light;

  Color _accent(Color light) => _isDark ? context.pesoAccent : light;

  Color _tone(Color light) =>
      _isDark ? Color.lerp(light, Colors.white, 0.42)! : light;

  Duration get _surfaceTransition => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 280);

  void _toggleDetails() => setState(() {
    _detailsExpanded = !_detailsExpanded;
  });

  Future<void> _scrollToSubmit() async {
    final target = _submitTarget.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
      alignment: 0.85,
    );
  }

  Widget _journeyStep({
    required Key key,
    required int number,
    required String title,
    required String subtitle,
    required bool complete,
    required bool active,
    required VoidCallback? onTap,
  }) {
    final accent = _tone(
      complete || active ? const Color(0xFF168456) : const Color(0xFF8A9B92),
    );
    final background = active
        ? _panel(const Color(0xFFF4FBF6))
        : complete
        ? _panel(const Color(0xFFE5F4EB))
        : _panel(const Color(0xFFF7F9F8));
    return Tooltip(
      key: key,
      message: onTap == null ? subtitle : 'Open $title',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active
                    ? accent.withValues(alpha: 0.65)
                    : complete
                    ? _border(const Color(0xFFC9E4D2))
                    : _border(const Color(0xFFE3EAE6)),
                width: active ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 25,
                  height: 25,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: complete || active ? accent : _surface(Colors.white),
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withValues(alpha: 0.4)),
                  ),
                  child: complete
                      ? const Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: Colors.white,
                        )
                      : Text(
                          '$number',
                          style: TextStyle(
                            color: active ? Colors.white : accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$number. $title',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textPrimary(const Color(0xFF0F2A1E)),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textSecondary(const Color(0xFF607369)),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _journeyCard(BuildContext context, {required bool compact}) {
    final submitted = data['applicationSubmitted'] == true;
    final currentStep = submitted ? 3 : 2;
    final progress = submitted ? 1.0 : 2 / 3;
    final steps = [
      _journeyStep(
        key: const Key('readiness-journey-profile'),
        number: 1,
        title: 'NSRP Profile',
        subtitle: 'Saved',
        complete: true,
        active: false,
        onTap: onEditQualifications,
      ),
      _journeyStep(
        key: const Key('readiness-journey-preview'),
        number: 2,
        title: 'Readiness Preview',
        subtitle: submitted ? 'Reviewed' : 'You are here',
        complete: submitted,
        active: !submitted,
        onTap: _toggleDetails,
      ),
      _journeyStep(
        key: const Key('readiness-journey-submit'),
        number: 3,
        title: 'Apply',
        subtitle: submitted ? 'Saved – waiting for PESO report' : 'Final step',
        complete: submitted,
        active: false,
        onTap: submitted || onSubmitApplication == null
            ? null
            : _scrollToSubmit,
      ),
    ];

    return Container(
      key: const Key('readiness-application-journey'),
      padding: EdgeInsets.all(compact ? 11 : 13),
      decoration: BoxDecoration(
        color: _panel(const Color(0xFFF7FAF8)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border(const Color(0xFFDCE9E1))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.directions_walk_rounded,
                    size: 16,
                    color: _accent(const Color(0xFF006D37)),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Your Application Journey',
                      style: TextStyle(
                        color: _textPrimary(const Color(0xFF254238)),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: context.pesoSoftGreen,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  'Step $currentStep of 3 • ${submitted ? 'Application saved' : 'Almost ready!'}',
                  style: TextStyle(
                    color: _accent(const Color(0xFF006D37)),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: progress),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 4,
                backgroundColor: _border(const Color(0xFFDCE8E0)),
                valueColor: AlwaysStoppedAnimation<Color>(
                  _accent(const Color(0xFF168456)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 490) {
                return Column(
                  children: [
                    for (var index = 0; index < steps.length; index++) ...[
                      if (index > 0) const SizedBox(height: 6),
                      SizedBox(width: double.infinity, child: steps[index]),
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  for (var index = 0; index < steps.length; index++) ...[
                    if (index > 0) const SizedBox(width: 7),
                    Expanded(child: steps[index]),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _qualificationBanner(
    Map<String, dynamic> report, {
    required bool compact,
  }) {
    final rawMatch = report['modelMatch'];
    final model = rawMatch is Map ? rawMatch : null;
    final status = report['aiMatchingStatus']?.toString() ?? 'unavailable';
    String heading;
    String explanation;
    String eyebrow;
    IconData icon;
    Color background;
    Color border;
    Color foreground;

    final storedFeedback = report['jobFeedback'];
    final feedback = storedFeedback is Map ? storedFeedback['feedback'] : null;
    final resultStatus = feedback is Map
        ? feedback['status']?.toString()
        : null;
    if (model != null &&
        (resultStatus == 'match' || resultStatus == 'no_match')) {
      final isMatch = resultStatus == 'match';
      eyebrow = 'YOUR JOB MATCH RESULT';
      heading = isMatch ? 'Good Match!' : 'Not a Match Yet';
      explanation = isMatch
          ? 'Congratulations! Your saved skills and experience relate to this job. PESO will confirm the exact qualifications.'
          : 'Your current skills do not closely match this job yet, or your profile does not show a listed requirement. Explore other jobs or still apply through PESO.';
      icon = isMatch
          ? Icons.check_circle_outline_rounded
          : Icons.lightbulb_outline_rounded;
      background = isMatch ? const Color(0xFFE8F4EB) : const Color(0xFFFFF4DF);
      border = isMatch ? const Color(0xFFC9E4D2) : const Color(0xFFE9CE91);
      foreground = isMatch ? const Color(0xFF006D37) : const Color(0xFF79500E);
    } else if (model != null) {
      final missing = model['missingMandatory'];
      final hasGaps = missing is List && missing.isNotEmpty;
      final readiness = (model['readiness'] ?? '').toString().toLowerCase();
      final confidence = (model['confidence'] ?? '').toString().toLowerCase();
      eyebrow = 'TRAINED MODEL CHECK COMPLETE';
      if (hasGaps) {
        heading = 'Potential qualification gaps to review';
        explanation =
            'The model flagged ${missing.length} requirement(s) for confirmation. This is not a rejection: you can still apply through PESO.';
        icon = Icons.fact_check_outlined;
        background = const Color(0xFFFFF4DF);
        border = const Color(0xFFE9CE91);
        foreground = const Color(0xFF79500E);
      } else if (confidence == 'low' &&
          (model['assessmentBasis'] == 'job_title_clues_only' ||
              model['assessmentBasis'] == 'occupation_category_clues_only' ||
              model['assessmentBasis'] == 'job_details_unverified')) {
        heading = model['assessmentBasis'] == 'job_title_clues_only'
            ? 'Job-title skills comparison completed'
            : model['assessmentBasis'] == 'occupation_category_clues_only'
            ? 'Occupation-category comparison completed'
            : 'Job reviewed — employer details need confirmation';
        explanation = 'The AI checked this role and your saved qualifications. Without clearly attributable employer criteria, it shows job-specific guidance instead of an unsupported numerical score. You can still apply.';
        icon = Icons.info_outline_rounded;
        background = const Color(0xFFE9F2F8);
        border = const Color(0xFFC5DAE8);
        foreground = const Color(0xFF245374);
      } else if (confidence == 'low' ||
          readiness.contains('more information')) {
        heading = 'More information needed';
        explanation = 'Your saved qualifications or the job requirements are incomplete. PESO can help verify them; you can still submit your application.';
        icon = Icons.info_outline_rounded;
        background = const Color(0xFFE9F2F8);
        border = const Color(0xFFC5DAE8);
        foreground = const Color(0xFF245374);
      } else if (readiness.contains('strong qualification alignment') ||
          readiness.contains('strong occupation-category similarity')) {
        final occupationOnly = model['occupationTaxonomy'] == 'ISCO-08';
        heading = occupationOnly
            ? 'Relevant occupation-category similarity'
            : 'Promising qualification alignment';
        explanation = occupationOnly
            ? 'Your saved career categories relate to this type of work. This does not prove that you meet the employer requirements, and PESO must verify them.'
            : 'The trained model found encouraging alignment. PESO and the employer still need to confirm the requirements.';
        icon = Icons.check_circle_outline_rounded;
        background = const Color(0xFFE8F4EB);
        border = const Color(0xFFC9E4D2);
        foreground = const Color(0xFF006D37);
      } else {
        heading = 'Some qualifications align';
        explanation = 'You have relevant experience or skills worth discussing. Additional training or evidence may help, and you can still apply through PESO.';
        icon = Icons.assignment_turned_in_outlined;
        background = const Color(0xFFEAF2F8);
        border = const Color(0xFFC5DAE8);
        foreground = const Color(0xFF245374);
      }
    } else {
      eyebrow = 'READINESS PREVIEW ONLY';
      icon = Icons.info_outline_rounded;
      background = const Color(0xFFFFF4DF);
      border = const Color(0xFFE9CE91);
      foreground = const Color(0xFF79500E);
      if (status == 'needs_recheck') {
        eyebrow = 'PROFILE UPDATED';
        heading = 'Your qualifications were saved';
        explanation = 'Recheck this job with your updated details. Any earlier AI result is no longer shown as current; you may still apply through PESO.';
      } else if (status == 'notice') {
        heading = 'Choose an individual role for AI matching';
        explanation = 'This is a multi-role hiring notice rather than a specific position. Select a named job opening for an AI check, or still send your application to PESO.';
      } else if (status == 'no_live_jobs') {
        heading = 'This posting cannot be scored right now';
        explanation = 'No eligible active individual role was available for the trained model. PESO can confirm the opening and consider your application.';
      } else if (status == 'missing_job') {
        heading = 'Job details need confirmation';
        explanation = 'The selected job could not be identified for an AI check. Your questionnaire is saved, and you can still contact PESO.';
      } else if (status == 'incomplete') {
        heading = 'AI check returned no verified result';
        explanation = 'The model did not return a usable result for this specific role. No qualification decision was made; you can still apply through PESO.';
      } else if (const <String>{
        'unauthenticated',
        'invalid_or_expired_token',
        'missing_bearer_token',
      }.contains(report['aiMatchingProblem'])) {
        heading = 'Sign in again to use AI matching';
        explanation = 'The authenticated qualification check could not proceed. Your questionnaire preview is still available and PESO can review your application.';
      } else if (report['aiMatchingProblem'] == 'api_unreachable') {
        heading = 'PESO Mini-AI could not be reached';
        explanation = 'The qualification service is not connected right now. No failure was assigned to you; you can still apply through PESO.';
      } else {
        heading = 'AI check unavailable — you can still apply';
        explanation = 'A trained-model qualification result was not confirmed. This preview uses your answers only; PESO can review your application directly.';
      }
    }

    if (_isDark) {
      background = context.pesoRaisedSurface;
      border = context.pesoBorder;
      foreground = _tone(foreground);
    }

    final message = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: foreground, size: compact ? 19 : 22),
        SizedBox(width: compact ? 8 : 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: TextStyle(
                  color: foreground,
                  fontSize: compact ? 11 : 11.5,
                  letterSpacing: 0.7,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                heading,
                style: TextStyle(
                  color: foreground,
                  fontSize: compact ? 12 : 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                explanation,
                style: TextStyle(
                  color: foreground,
                  height: 1.45,
                  fontSize: compact ? 12 : 12.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final recheckButton = onRecheck == null
        ? null
        : OutlinedButton.icon(
            key: const Key('recheck_saved_job'),
            onPressed: onRecheck,
            icon: const Icon(Icons.refresh_rounded, size: 12),
            label: const Text('Recheck'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 29),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: foreground,
              side: BorderSide(color: border),
              textStyle: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
    return Semantics(
      container: true,
      child: Container(
        key: const Key('qualification_status_banner'),
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 11 : 13),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(17),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (recheckButton == null ||
                report['applicationSubmitted'] == true) {
              return message;
            }
            if (constraints.maxWidth < 500) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  message,
                  Align(alignment: Alignment.centerRight, child: recheckButton),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: message),
                const SizedBox(width: 8),
                recheckButton,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _checkStatusNotice({required bool compact}) {
    if (data['modelMatch'] is Map || data['applicationSubmitted'] == true) {
      return const SizedBox.shrink();
    }
    final profileNeedsRecheck = data['aiMatchingStatus'] == 'needs_recheck';
    return Container(
      key: const Key('readiness-check-status-notice'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: _panel(const Color(0xFFF0F6F2)),
        border: Border.all(color: _border(const Color(0xFFDCE9E1))),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            color: _textSecondary(const Color(0xFF607369)),
            size: 15,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profileNeedsRecheck
                      ? 'Your profile was updated'
                      : 'We could not check this job',
                  style: TextStyle(
                    color: _textPrimary(const Color(0xFF40564B)),
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  profileNeedsRecheck
                      ? 'Please recheck using your updated details. You can still apply or ask PESO for help.'
                      : 'Please try again. You can still apply or ask PESO for help.',
                  style: TextStyle(
                    color: _textSecondary(const Color(0xFF607369)),
                    fontSize: compact ? 11.5 : 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: _panel(const Color(0xFFFFF4DF)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border(const Color(0xFFE9CE91))),
            ),
            child: Text(
              'Preview mode',
              style: TextStyle(
                color: _tone(const Color(0xFF79500E)),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _readinessDetailsDrawer({
    required bool compact,
    required int answerCount,
    required Widget details,
  }) {
    return Material(
      key: const Key('readiness-details-drawer'),
      color: _panel(const Color(0xFFF5F8F6)),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: _border(const Color(0xFFDCE9E1))),
        borderRadius: BorderRadius.circular(11),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 500;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const Key('readiness-details-toggle'),
                onTap: _toggleDetails,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        color: _accent(const Color(0xFF006D37)),
                        size: 15,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'View readiness details, checklist & $answerCount answers',
                              style: TextStyle(
                                color: _textPrimary(const Color(0xFF254238)),
                                fontSize: compact ? 12 : 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tap to inspect next steps, requirements, or update your NSRP profile',
                              maxLines: narrow ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _textSecondary(const Color(0xFF607369)),
                                fontSize: compact ? 11 : 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!narrow) ...[
                        const SizedBox(width: 8),
                        Text(
                          _detailsExpanded ? 'Tap to close' : 'Tap to open',
                          style: TextStyle(
                            color: _textSecondary(const Color(0xFF607369)),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(width: 5),
                      AnimatedRotation(
                        turns: _detailsExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeInOut,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: _textSecondary(const Color(0xFF607369)),
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ClipRect(
                child: AnimatedSize(
                  alignment: Alignment.topCenter,
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeInOutCubic,
                  child: _detailsExpanded
                      ? Padding(
                          padding: EdgeInsets.fromLTRB(
                            compact ? 9 : 12,
                            0,
                            compact ? 9 : 12,
                            compact ? 9 : 12,
                          ),
                          child: details,
                        )
                      : const SizedBox(width: double.infinity, height: 0),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _journeyGuidanceCard({required bool compact}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 10),
    padding: EdgeInsets.all(compact ? 9 : 11),
    decoration: BoxDecoration(
      color: _panel(const Color(0xFFF8FBF9)),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _border(const Color(0xFFE2EBE5))),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How your application journey works',
          style: TextStyle(
            color: _textPrimary(const Color(0xFF254238)),
            fontSize: compact ? 12 : 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 7),
        for (final (index, text) in <(int, String)>[
          (
            1,
            'NSRP Profile — your saved career details are used for this job review.',
          ),
          (
            2,
            'Readiness Preview — guidance only; it is not a pass/fail or hiring decision.',
          ),
          (3, 'Apply — save your application for the next PESO report.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 15,
                  height: 15,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.pesoSoftGreen,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$index',
                    style: TextStyle(
                      color: _accent(const Color(0xFF006D37)),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: _textSecondary(const Color(0xFF4A5E54)),
                      fontSize: compact ? 11.5 : 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  static List<String> _lines(Object? raw) => raw is List
      ? raw
            .map((entry) => entry.toString().trim())
            .where((entry) => entry.isNotEmpty)
            .toList(growable: false)
      : const <String>[];

  Widget _section(
    String heading,
    IconData icon,
    Color accent,
    List<String> lines, {
    required bool compact,
  }) {
    if (lines.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.all(compact ? 11 : 13),
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: _panel(const Color(0xFFF8FBF9)),
        border: Border.all(color: _border(const Color(0xFFDCE9E1))),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: compact ? 15 : 17),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  heading,
                  style: TextStyle(
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: FontWeight.w800,
                    color: _textPrimary(const Color(0xFF0F2A1E)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: compact ? 12 : 14,
                    color: accent,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        color: _textPrimary(const Color(0xFF40564B)),
                        height: 1.35,
                        fontSize: compact ? 12 : 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionPair({
    required String firstTitle,
    required IconData firstIcon,
    required Color firstColor,
    required List<String> firstLines,
    required String secondTitle,
    required IconData secondIcon,
    required Color secondColor,
    required List<String> secondLines,
    required bool compact,
  }) {
    if (firstLines.isEmpty && secondLines.isEmpty) {
      return const SizedBox.shrink();
    }
    if (firstLines.isEmpty) {
      return _section(
        secondTitle,
        secondIcon,
        secondColor,
        secondLines,
        compact: compact,
      );
    }
    if (secondLines.isEmpty) {
      return _section(
        firstTitle,
        firstIcon,
        firstColor,
        firstLines,
        compact: compact,
      );
    }
    final first = _section(
      firstTitle,
      firstIcon,
      firstColor,
      firstLines,
      compact: compact,
    );
    final second = _section(
      secondTitle,
      secondIcon,
      secondColor,
      secondLines,
      compact: compact,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 500) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  static String _label(String key) {
    const labels = <String, String>{
      'experience': 'Related experience',
      'workLocation': 'Preferred work location',
      'availability': 'Start date',
      'schedule': 'Work schedule',
      'skills': 'Task familiarity',
      'interview': 'Interview readiness',
      'driverLicense': 'Driving license',
      'certificate': 'Certifications',
      'officeTools': 'Office and digital skills',
      'customerService': 'Customer service',
      'handsOn': 'Hands-on skills',
      'support': 'Desired support',
      'preference': 'Career priorities',
    };
    return labels[key] ?? key;
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final rawAnswers = data['answers'];
    final answers = rawAnswers is Map
        ? Map<String, dynamic>.from(rawAnswers)
        : const <String, dynamic>{};
    final strengths = _lines(data['strengths']);
    final improvements = _lines(data['improvements']);
    final savedAnswerCount = answers.length.clamp(0, 10);
    final answerProgress = savedAnswerCount / 10.0;
    final company = data['company']?.toString() ?? 'Employer';
    final initials = company
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.substring(0, 1).toUpperCase())
        .join();
    return AnimatedContainer(
      key: const Key('readiness-report-card'),
      duration: _surfaceTransition,
      curve: Curves.easeInOutCubic,
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 13 : 17),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _surface(Colors.white),
        border: Border.all(color: _border(const Color(0xFFD5E6DA))),
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _isDark ? 0.14 : 0.055),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _journeyCard(context, compact: compact),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              _ReadinessTag(
                label: 'Career readiness',
                icon: Icons.auto_awesome_outlined,
                background: Color(0xFFEAF5ED),
                border: Color(0xFFD5E8DB),
              ),
              _ReadinessTag(
                label: 'No pass or fail',
                background: Color(0xFFF4F7F4),
                border: Color(0xFFDDE7DF),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final identity = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _panel(const Color(0xFFE9F2F8)),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      initials.isEmpty ? 'JOB' : initials,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _tone(const Color(0xFF245374)),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data['job']?.toString() ?? 'Job opportunity',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 15 : 17,
                            height: 1.15,
                            fontWeight: FontWeight.w900,
                            color: _textPrimary(const Color(0xFF0F2A1E)),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          company,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textPrimary(const Color(0xFF40564B)),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if ((data['location']?.toString().trim() ?? '')
                            .isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            data['location'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _textSecondary(const Color(0xFF607369)),
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
              final answerBadge = Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: context.pesoSoftGreen,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border(const Color(0xFFD5E8DB))),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 27,
                      height: 27,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: answerProgress,
                            strokeWidth: 2.5,
                            backgroundColor: _border(const Color(0xFFD5E8DB)),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              _accent(const Color(0xFF168456)),
                            ),
                          ),
                          Text(
                            '$savedAnswerCount/10',
                            style: TextStyle(
                              color: _accent(const Color(0xFF006D37)),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 7),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ANSWERS SAVED',
                          style: TextStyle(
                            color: _textSecondary(const Color(0xFF607369)),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          savedAnswerCount == 10
                              ? 'Ready to Apply'
                              : 'Application preview',
                          style: TextStyle(
                            color: _textPrimary(const Color(0xFF0F2A1E)),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'NSRP profile checked',
                          style: TextStyle(
                            color: _textSecondary(const Color(0xFF607369)),
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
              if (constraints.maxWidth < 500) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    identity,
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: answerBadge),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: identity),
                  const SizedBox(width: 10),
                  answerBadge,
                ],
              );
            },
          ),
          const SizedBox(height: 11),
          _qualificationBanner(data, compact: compact),
          QualificationDecisionPanel(
            report: data,
            onAnswerAppeal: widget.onAnswerAppeal,
            appealBusy: widget.appealBusy,
          ),
          const SizedBox(height: 10),
          _readinessDetailsDrawer(
            compact: compact,
            answerCount: answers.length,
            details: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _journeyGuidanceCard(compact: compact),
                _checkStatusNotice(compact: compact),
                if (data['jobFeedback'] is Map) ...[
                  const SizedBox(height: 12),
                  Builder(
                    builder: (context) {
                      final detail = Map<String, dynamic>.from(
                        data['jobFeedback'] as Map,
                      );
                      final evidence = detail['feedback'];
                      if (evidence is! Map) return const SizedBox.shrink();
                      final explanation = Map<String, dynamic>.from(evidence);
                      final rawRelated = detail['recommendations'];
                      final related = rawRelated is List
                          ? rawRelated.whereType<Map>().take(3).toList()
                          : <Map>[];
                      return Container(
                        key: const Key('saved-gemini-job-explanation'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: _panel(const Color(0xFFF5F8F7)),
                          border: Border.all(
                            color: _border(const Color(0xFFDCE8E1)),
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              explanation['headline']?.toString() ??
                                  'Your evaluation summary',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              explanation['explanation']?.toString() ?? '',
                              style: const TextStyle(fontSize: 13, height: 1.5),
                            ),
                            if (explanation['explanationSource'] ==
                                'gemini') ...[
                              const SizedBox(height: 6),
                              Text(
                                'Explained by Gemini from your saved Go evaluation.',
                                style: TextStyle(
                                  color: _textSecondary(
                                    const Color(0xFF607369),
                                  ),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            if (related.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Text(
                                'Related openings to explore',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              ...related.map(
                                (job) => Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    '• ${job['title']?.toString() ?? 'Related job'} — ${job['company']?.toString() ?? 'Employer'}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'These are related career fields, not guaranteed eligibility.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _textSecondary(
                                    const Color(0xFF617269),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (onEditQualifications != null &&
                    (data['modelMatch'] is! Map ||
                        (data['modelMatch'] as Map)['confidence'] == 'low' ||
                        ((data['modelMatch'] as Map)['missingMandatory']
                                is List &&
                            ((data['modelMatch'] as Map)['missingMandatory']
                                    as List)
                                .isNotEmpty))) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('edit_nsrp_from_readiness'),
                        onPressed: onEditQualifications,
                        icon: const Icon(Icons.edit_note_outlined, size: 14),
                        label: const Text('Update NSRP career details'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (onEditPersonalInfo != null)
                        OutlinedButton.icon(
                          onPressed: onEditPersonalInfo,
                          icon: const Icon(Icons.person_outline, size: 14),
                          label: const Text('Edit personal information'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 17),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(compact ? 11 : 13),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: _isDark
                          ? [context.pesoSoftGreen, context.pesoRaisedSurface]
                          : [const Color(0xFFE8F4EB), const Color(0xFFF8FCF8)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border(const Color(0xFFD4E8DA))),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'YOUR PATH FORWARD',
                        style: TextStyle(
                          color: _accent(const Color(0xFF006D37)),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        data['message']?.toString() ??
                            'Here are some possible next steps.',
                        style: TextStyle(
                          color: _textPrimary(const Color(0xFF354C42)),
                          height: 1.4,
                          fontSize: compact ? 12 : 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (data['modelMatch'] is Map) ...[
                  Builder(
                    builder: (context) {
                      final match = Map<String, dynamic>.from(
                        data['modelMatch'] as Map,
                      );
                      final basis = match['assessmentBasis']?.toString() ?? '';
                      final matchedOccupations = _lines(
                        match['matchedOccupationFields'],
                      ).map((s) => s.replaceAll('_', ' ')).toList();
                      final occupationIdeas = _lines(
                        match['occupationFieldsToExplore'],
                      ).map((s) => s.replaceAll('_', ' ')).toList();
                      final matchedClues = _lines(match['matchedTitleClues'])
                          .map((skill) => skill.replaceAll('_', ' '))
                          .toList();
                      final exploreClues = _lines(match['skillsToExplore'])
                          .map((skill) => skill.replaceAll('_', ' '))
                          .toList();
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _panel(const Color(0xFFF0F7F2)),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _border(const Color(0xFFD5E8DB)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'OCCUPATION & ROLE COMPARISON',
                              style: TextStyle(
                                color: _accent(const Color(0xFF006D37)),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (match['confidence']?.toString().toLowerCase() ==
                                'low') ...[
                              Text(
                                'Partial comparison completed — review available evidence',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: _tone(const Color(0xFF245374)),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'The job and your saved qualifications were checked. A numeric score is withheld because specific requirements or applicant evidence still need verification. Relevant skills and actionable review items are shown below. This is not a failed qualification, and you can still apply.',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: _textSecondary(
                                    const Color(0xFF4A5E54),
                                  ),
                                ),
                              ),
                              if (basis == 'job_title_clues_only' ||
                                  basis == 'occupation_category_clues_only' ||
                                  basis == 'job_details_unverified') ...[
                                const SizedBox(height: 10),
                                Text(
                                  basis == 'job_title_clues_only' ||
                                          basis ==
                                              'occupation_category_clues_only'
                                      ? 'Evidence available: general occupation-category or job-title clues only. These are guidance, NOT employer-confirmed qualification requirements.'
                                      : 'Evidence available: job title only. No reliably attributable role requirements or recognizable skill clues were found.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: _textSecondary(
                                      const Color(0xFF4A5E54),
                                    ),
                                  ),
                                ),
                                if (matchedClues.isNotEmpty) ...[
                                  const SizedBox(height: 9),
                                  Text(
                                    'Skills in your profile related to this title: ${matchedClues.join(', ')}',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                                if (exploreClues.isNotEmpty) ...[
                                  const SizedBox(height: 7),
                                  Text(
                                    'Possible skills to explore: ${exploreClues.join(', ')}. These are not confirmed employer requirements.',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ],
                            ] else ...[
                              Text(
                                '${match['score'] ?? '—'}/100 — ${match['readiness'] ?? 'Needs review'}',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Evidence confidence: ${match['confidence'] ?? 'unknown'}. '
                                'The number reflects occupational similarity from taxonomy-trained examples; it does not establish hiring eligibility, licenses, or employment probability.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _textSecondary(
                                    const Color(0xFF4A5E54),
                                  ),
                                ),
                              ),
                            ],
                            if (matchedOccupations.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                'Relevant occupation categories from your saved NSRP/resume: ${matchedOccupations.join(', ')}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            if (occupationIdeas.isNotEmpty) ...[
                              const SizedBox(height: 9),
                              Text(
                                'Occupation fields to explore: ${occupationIdeas.join(', ')}. These are not mandatory employer qualifications.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            if (match['missingSkills'] is List &&
                                (match['missingSkills'] as List).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 9),
                                child: Text(
                                  'Skills to consider: ${(match['missingSkills'] as List).join(', ')}',
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                ],
                _sectionPair(
                  firstTitle: 'Your practical next steps',
                  firstIcon: Icons.route_outlined,
                  firstColor: const Color(0xFF006D37),
                  firstLines: _lines(data['nextSteps']),
                  secondTitle: 'Requirements to confirm with the employer',
                  secondIcon: Icons.fact_check_outlined,
                  secondColor: const Color(0xFF315E76),
                  secondLines: _lines(data['requirements']),
                  compact: compact,
                ),
                if (strengths.isNotEmpty || improvements.isNotEmpty) ...[
                  _section(
                    'What you already bring',
                    Icons.stars_rounded,
                    const Color(0xFF006D37),
                    strengths,
                    compact: compact,
                  ),
                  _section(
                    'Areas worth building',
                    Icons.tips_and_updates_outlined,
                    const Color(0xFF92611D),
                    improvements,
                    compact: compact,
                  ),
                ],
                if (answers.isNotEmpty) ...[
                  Container(
                    key: const Key('readiness-questionnaire-answers'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(top: 2, bottom: 5),
                    decoration: BoxDecoration(
                      color: _panel(const Color(0xFFF7FAF8)),
                      border: Border.all(
                        color: _border(const Color(0xFFDCE9E1)),
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.fact_check_outlined,
                          color: _accent(const Color(0xFF006D37)),
                          size: 15,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Review my questionnaire answers',
                            style: TextStyle(
                              color: _textPrimary(const Color(0xFF254238)),
                              fontSize: compact ? 12 : 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${answers.length} answers recorded',
                          style: TextStyle(
                            color: _textSecondary(const Color(0xFF607369)),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final entry in answers.entries)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      title: Text(
                        _label(entry.key),
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        entry.value?.toString() ?? '',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 11),
          if (data['applicationSubmitted'] == true)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: context.pesoSoftGreen,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _border(const Color(0xFFC9E4D2))),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.mark_email_read_outlined,
                    color: _accent(const Color(0xFF006D37)),
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Application saved – waiting for PESO report. The IT Admin sends saved applications to PESO Montalban for review; this does not guarantee selection.',
                      style: TextStyle(
                        color: _textPrimary(const Color(0xFF0F2A1E)),
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (onSubmitApplication != null)
            SizedBox(
              key: _submitTarget,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF125D3E), Color(0xFF07966B)],
                  ),
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x25236349),
                      blurRadius: 5,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: FilledButton.icon(
                  key: const Key('readiness-submit-application'),
                  onPressed: submitting ? null : onSubmitApplication,
                  icon: submitting
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_outlined, size: 15),
                  label: Text(
                    submitting
                        ? 'Submitting to PESO...'
                        : answers.length < 10
                        ? 'Continue application: 10 PESO questions'
                        : 'Apply for this job',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size(0, 42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            data['modelMatch'] is Map
                ? 'The occupational similarity model was trained on broad taxonomy examples, not real hiring outcomes. PESO must confirm employer requirements; this is never an automatic hiring decision.'
                : data['aiMatchingStatus'] == 'needs_recheck'
                ? 'Your qualifications have changed; recheck this job when ready. PESO can still review your application.'
                : 'The trained matching result was unavailable or incomplete. This informational readiness preview is not a hiring decision.',
            style: TextStyle(
              color: _textSecondary(const Color(0xFF667B70)),
              fontSize: compact ? 11.5 : 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
