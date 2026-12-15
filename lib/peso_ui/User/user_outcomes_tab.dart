import 'package:flutter/material.dart';

import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import 'user_job_feed_tab.dart'; // Imports FadeSlideEntrance
import 'readiness_report_card.dart';
import 'peso_submission_sheet.dart';

class UserOutcomesTab extends StatelessWidget {
  final List<Map<String, dynamic>> assessmentOutcomes;
  final List<Map<String, dynamic>> applications;
  final bool applicationsLoading;
  final String? applicationsError;
  final String? focusedApplicationId;
  final VoidCallback? onRefreshApplications;
  final String Function(String) translate;
  final Color primary;
  final Color textDark;
  final Color textLight;
  final ValueChanged<Map<String, dynamic>>? onSubmitReadiness;
  final ValueChanged<Map<String, dynamic>>? onEditQualifications;
  final VoidCallback? onEditPersonalInfo;
  final ValueChanged<Map<String, dynamic>>? onRecheckReadiness;
  final ValueChanged<Map<String, dynamic>?>? onContactPeso;

  /// Opens "Send Application to PESO" for one saved application.
  final ValueChanged<Map<String, dynamic>>? onSendToPeso;
  final String? submittingReportId;
  final bool showApplicationTracker;

  final ValueChanged<Map<String, dynamic>>? onAnswerAppeal;
  final String? appealReportId;

  /// "Chat PESO" buttons and the direct concern card are hidden by default
  /// (product decision, 2026-12-06). The code is kept so it can be turned
  /// back on without rebuilding it.
  final bool showPesoChat;

  const UserOutcomesTab({
    super.key,
    required this.assessmentOutcomes,
    this.showApplicationTracker = false,
    this.applications = const [],
    this.applicationsLoading = false,
    this.applicationsError,
    this.focusedApplicationId,
    this.onRefreshApplications,
    required this.translate,
    required this.primary,
    required this.textDark,
    required this.textLight,
    this.onSubmitReadiness,
    this.onEditQualifications,
    this.onEditPersonalInfo,
    this.onRecheckReadiness,
    this.onContactPeso,
    this.onSendToPeso,
    this.submittingReportId,
    this.showPesoChat = false,
    this.onAnswerAppeal,
    this.appealReportId,
  });

  Color _surface(BuildContext context, [Color light = Colors.white]) =>
      context.isPesoDark ? context.pesoSurface : light;

  Color _panel(BuildContext context, Color light) =>
      context.isPesoDark ? context.pesoRaisedSurface : light;

  Color _border(BuildContext context, Color light) =>
      context.isPesoDark ? context.pesoBorder : light;

  Color _primaryText(BuildContext context) =>
      context.isPesoDark ? context.pesoTextPrimary : textDark;

  Color _secondaryText(BuildContext context) =>
      context.isPesoDark ? context.pesoTextSecondary : textLight;

  Color _accent(BuildContext context) =>
      context.isPesoDark ? context.pesoAccent : primary;

  Color _statusColor(BuildContext context, Color light) =>
      context.isPesoDark ? Color.lerp(light, Colors.white, 0.42)! : light;

  Duration _surfaceTransition(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 600;
    final medium = screenWidth < 1024;
    final readinessOutcomes = assessmentOutcomes
        .where((outcome) => outcome['status'] == 'readiness')
        .toList(growable: false);
    final otherOutcomes = assessmentOutcomes
        .where((outcome) => outcome['status'] != 'readiness')
        .toList(growable: false);
    final hasReadiness = readinessOutcomes.isNotEmpty;
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? 16 : (medium ? 24 : 50)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasReadiness) ...[
                _buildCareerReadinessHeader(context, compact),
                const SizedBox(height: 12),
                ...List.generate(
                  readinessOutcomes.length,
                  (index) => _buildReadinessOutcomeCard(
                    readinessOutcomes[index],
                    index: index,
                  ),
                ),
              ],
              if (showApplicationTracker && !hasReadiness)
                _buildApplicationTrackerSection(context, compact),
              if (showApplicationTracker && hasReadiness) ...[
                const SizedBox(height: 12),
                _buildApplicationTrackerSection(context, compact),
              ],
              if (assessmentOutcomes.isEmpty) ...[
                const SizedBox(height: 20),
                _buildEmptyAssessments(context, compact),
              ] else if (otherOutcomes.isNotEmpty) ...[
                const SizedBox(height: 24),
                _buildCareerOutcomesHeader(context, compact),
                ...List.generate(
                  otherOutcomes.length,
                  (index) => FadeSlideEntrance(
                    delay: 90 + (index.clamp(0, 4) * 55),
                    child: _buildOtherOutcomeCard(
                      context,
                      otherOutcomes[index],
                      compact: compact,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCareerReadinessHeader(
    BuildContext context,
    bool compact,
  ) => FadeSlideEntrance(
    delay: 0,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 20,
              decoration: BoxDecoration(
                color: _accent(context),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                translate('Career Readiness'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _primaryText(context),
                  fontSize: compact ? 19 : 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: context.pesoSoftGreen,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.pesoBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    color: _accent(context),
                    size: 11,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    translate('Saved Assessment'),
                    style: TextStyle(
                      color: _accent(context),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Text(
            translate(
              'Your saved assessments, skill gaps, and practical next steps.',
            ),
            style: TextStyle(
              color: _secondaryText(context),
              fontSize: compact ? 12 : 12.5,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildApplicationTrackerSection(BuildContext context, bool compact) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideEntrance(
            delay: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 20,
                      decoration: BoxDecoration(
                        color: _accent(context),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        translate('Application Tracker'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _primaryText(context),
                          fontSize: compact ? 19 : 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    translate(
                      'Track each application you saved. Use "Send Application to PESO" to email your Resume and PESO Form to PESO Montalban, then wait for PESO to contact you.',
                    ),
                    style: TextStyle(
                      color: _secondaryText(context),
                      fontSize: compact ? 12.5 : 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _buildApplicationStatusSummary(context, compact),
          const SizedBox(height: 14),
          _buildApplicationHistory(context, compact),
          if (showPesoChat) ...[
            const SizedBox(height: 14),
            _buildDirectPesoContactCard(context, compact),
          ],
        ],
      );

  Widget _buildCareerOutcomesHeader(
    BuildContext context,
    bool compact,
  ) => FadeSlideEntrance(
    delay: 0,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.insights_rounded, color: _accent(context), size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  translate('Career Outcomes & Action Plans'),
                  style: TextStyle(
                    color: _primaryText(context),
                    fontSize: compact ? 17 : 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Text(
              translate(
                'Your saved assessments, skill gaps, and practical next steps.',
              ),
              style: TextStyle(
                color: _secondaryText(context),
                fontSize: compact ? 12 : 12.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildReadinessOutcomeCard(
    Map<String, dynamic> outcome, {
    required int index,
  }) => FadeSlideEntrance(
    delay: 90 + (index.clamp(0, 4) * 55),
    child: ReadinessReportCard(
      data: outcome,
      submitting:
          submittingReportId != null &&
          submittingReportId == outcome['createdAt']?.toString(),
      onSubmitApplication: onSubmitReadiness == null
          ? null
          : () => onSubmitReadiness!(outcome),
      onEditQualifications: onEditQualifications == null
          ? null
          : () => onEditQualifications!(outcome),
      onEditPersonalInfo: onEditPersonalInfo,
      onRecheck: onRecheckReadiness == null
          ? null
          : () => onRecheckReadiness!(outcome),
      onAnswerAppeal: onAnswerAppeal == null
          ? null
          : () => onAnswerAppeal!(outcome),
      appealBusy:
          appealReportId != null &&
          appealReportId == outcome['createdAt']?.toString(),
    ),
  );

  Widget _buildOtherOutcomeCard(
    BuildContext context,
    Map<String, dynamic> outcome, {
    required bool compact,
  }) {
    if (outcome['status'] == 'passed') {
      return _buildPassCard(context, outcome, compact: compact);
    }
    if (outcome['status'] == 'recommended') {
      return _buildRecommendationCard(context, outcome, compact: compact);
    }
    return _buildActionPlanCard(context, outcome, compact: compact);
  }

  Widget _buildEmptyAssessments(BuildContext context, bool compact) =>
      Container(
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 16 : 20),
        decoration: BoxDecoration(
          color: _surface(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _border(context, const Color(0xFFDDE8E2))),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.pesoSoftGreen,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.analytics_rounded,
                color: _accent(context),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Assessments Evaluated Yet',
                    style: TextStyle(
                      color: _primaryText(context),
                      fontSize: compact ? 14 : 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Evaluate a job in the Job Feed to create a career plan.',
                    style: TextStyle(
                      color: _secondaryText(context),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildPassCard(
    BuildContext context,
    Map<String, dynamic> data, {
    required bool compact,
  }) {
    return AnimatedContainer(
      key: const ValueKey('career-outcome-passed'),
      duration: _surfaceTransition(context),
      curve: Curves.easeInOutCubic,
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFFCFEFD)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(context, const Color(0xFFCDE6D7))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.04,
            ),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.pesoSoftGreen,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.check_circle_outline_rounded,
                  color: _statusColor(context, const Color(0xFF168456)),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data['job']?.toString() ?? 'Career outcome',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 14 : 16,
                        fontWeight: FontWeight.w800,
                        color: _primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data['company']?.toString() ?? 'PESO career guidance',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 12 : 12.5,
                        color: _secondaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _outcomeBadge(
                'PRE-VETTED',
                _statusColor(context, const Color(0xFF168456)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: _panel(context, const Color(0xFFF2F8F4)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              data['message']?.toString() ??
                  'Your saved background was reviewed for this role.',
              style: TextStyle(
                color: _primaryText(context),
                fontSize: compact ? 12.5 : 13,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Score: ${data['score'] ?? 'N/A'}% • Decision-support only',
            style: TextStyle(
              color: _secondaryText(context),
              fontSize: compact ? 11.5 : 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _outcomeBadge(String label, Color color) => Container(
    constraints: const BoxConstraints(maxWidth: 150),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  /// JSON restores arrays as `List<dynamic>`; never cast them to `List<String>`.
  /// Ignore malformed entries while retaining valid text and numeric labels.
  static List<String> _outcomeLabels(dynamic value) {
    if (value is! List) return const <String>[];
    return value
        .where((entry) => entry is String || entry is num)
        .map((entry) => entry.toString().trim())
        .where((entry) => entry.isNotEmpty)
        .toList(growable: false);
  }

  Widget _buildActionPlanCard(
    BuildContext context,
    Map<String, dynamic> data, {
    required bool compact,
  }) {
    final job = data['job']?.toString() ?? 'Career option';
    final company = data['company']?.toString() ?? 'PESO career guidance';
    final training = data['training']?.toString().trim() ?? '';
    final skillGaps = _outcomeLabels(data['failed_skills']);
    final alternativeJobs = _outcomeLabels(data['alt_jobs']);

    return AnimatedContainer(
      key: const ValueKey('career-outcome-action-plan'),
      duration: _surfaceTransition(context),
      curve: Curves.easeInOutCubic,
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(context, const Color(0xFFF0DFC5))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.04,
            ),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _panel(context, const Color(0xFFFFF3E2)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.psychology_alt_rounded,
                  color: _statusColor(context, const Color(0xFFB36B12)),
                  size: 20,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI CAREER ACTION PLAN',
                      style: TextStyle(
                        color: _statusColor(context, const Color(0xFFB36B12)),
                        fontWeight: FontWeight.w900,
                        fontSize: 11.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$job @ $company',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 15,
                        fontWeight: FontWeight.w800,
                        color: _primaryText(context),
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _outcomeBadge(
                'UPSKILLING',
                _statusColor(context, const Color(0xFFB36B12)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: _border(context, Colors.grey.shade200)),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final skillSection = _buildActionPlanSection(
                context,
                'Identified Skill Gaps',
                Icons.build_circle_outlined,
                skillGaps,
                emptyMessage: 'No skill gaps were listed.',
                color: const Color(0xFFB94C4C),
                compact: compact,
              );
              final jobSection = _buildActionPlanSection(
                context,
                'Alternative Local Jobs',
                Icons.work_outline_rounded,
                alternativeJobs,
                emptyMessage: 'No alternative roles were listed.',
                color: const Color(0xFF006D37),
                compact: compact,
              );
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    skillSection,
                    const SizedBox(height: 10),
                    jobSection,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: skillSection),
                  const SizedBox(width: 10),
                  Expanded(child: jobSection),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: EdgeInsets.all(compact ? 11 : 13),
            decoration: BoxDecoration(
              color: _panel(context, const Color(0xFFF2F7FC)),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: _border(context, const Color(0xFFDCE9F5)),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final heading = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: _surface(context),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        Icons.school_outlined,
                        color: _statusColor(context, const Color(0xFF245374)),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Recommended TESDA Course',
                            style: TextStyle(
                              color: _statusColor(
                                context,
                                const Color(0xFF245374),
                              ),
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            training.isEmpty
                                ? 'No training recommendation recorded.'
                                : training,
                            softWrap: true,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: compact ? 12.5 : 13,
                              color: _primaryText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final button = FilledButton.icon(
                  key: const Key('action-plan-peso-chat'),
                  onPressed: onContactPeso == null
                      ? null
                      : () => onContactPeso!({
                          'jobTitle': job,
                          'training': training,
                        }),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                  label: const Text('Chat PESO'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _accent(context),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                );
                if (!showPesoChat) return heading;
                if (constraints.maxWidth < 520) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      heading,
                      const SizedBox(height: 9),
                      button,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 10),
                    button,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionPlanSection(
    BuildContext context,
    String title,
    IconData icon,
    List<String> labels, {
    required String emptyMessage,
    required Color color,
    required bool compact,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _panel(context, const Color(0xFFFAFBFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border(context, const Color(0xFFE9EDF0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: _statusColor(context, color)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: _primaryText(context),
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (labels.isEmpty)
            Text(
              emptyMessage,
              style: TextStyle(
                color: _secondaryText(context),
                fontSize: compact ? 12 : 12.5,
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: labels.map((label) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _panel(context, Colors.white),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: _statusColor(
                        context,
                        color,
                      ).withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: _statusColor(context, color),
                      fontWeight: FontWeight.w700,
                      fontSize: compact ? 11.5 : 12,
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  /// 0 = Saved (not yet sent), 1 = Sent to PESO. Applying only saves the
  /// application; the jobseeker sends it to PESO by email from this screen.
  /// Admin-side statuses are kept for compatibility but are not user actions.
  int _trackerStage(String value) => switch (value.trim().toLowerCase()) {
    'pending' || 'submitted' => 0,
    'under_review' ||
    'in_review' ||
    'reviewing' ||
    'ongoing' ||
    'in_progress' ||
    'processing' ||
    'action_required' ||
    'needs_action' ||
    'needs_documents' => 1,
    'matched' || 'accepted' || 'rejected' => 2,
    _ => -1,
  };

  String _officialApplicationStatus(String value) =>
      switch (value.trim().toLowerCase()) {
        'pending' || 'submitted' => 'Saved — not yet sent to PESO',
        'under_review' ||
        'in_review' ||
        'reviewing' ||
        'ongoing' ||
        'in_progress' ||
        'processing' ||
        'action_required' ||
        'needs_action' ||
        'needs_documents' => 'Sent to PESO — waiting for PESO to contact you',
        'matched' => 'Sent to PESO — matched by PESO',
        'accepted' => 'Sent to PESO',
        'rejected' => 'Sent to PESO — not selected',
        _ => 'Status unavailable',
      };

  PesoTone _statusTone(String value) => switch (value.trim().toLowerCase()) {
    'pending' || 'submitted' => PesoTone.gold,
    'under_review' ||
    'in_review' ||
    'reviewing' ||
    'ongoing' ||
    'in_progress' ||
    'processing' ||
    'action_required' ||
    'needs_action' ||
    'needs_documents' => PesoTone.info,
    'matched' => PesoTone.success,
    'accepted' => PesoTone.info,
    'rejected' => PesoTone.neutral,
    _ => PesoTone.neutral,
  };

  Color _trackerColor(BuildContext context, int stage) =>
      _statusColor(context, switch (stage) {
        0 => const Color(0xFFB7862B),
        1 => const Color(0xFF1F7A9C),
        2 => const Color(0xFF006D37),
        _ => const Color(0xFF82918A),
      });

  String _applicationTimestamp(dynamic raw) {
    final parsed = DateTime.tryParse(raw?.toString() ?? '');
    if (parsed == null) return 'Date unavailable';
    final ph = parsed.toUtc().add(const Duration(hours: 8));
    final formatted = ph.toIso8601String().replaceFirst('T', ' ');
    return '${formatted.substring(0, 16)} PHT';
  }

  int _effectiveStage(Map<String, dynamic> application) {
    final status = application['status']?.toString() ?? 'submitted';
    final raw = _trackerStage(status);
    if (raw <= 0 && pesoSubmissionStatusOf(application) == 'sent') return 1;
    return raw;
  }

  int _countApplicationsAtStage(int stage) => applications.where((application) {
    return _effectiveStage(application) == stage;
  }).length;

  Widget _buildApplicationStatusSummary(BuildContext context, bool compact) {
    final summaries = <(String, IconData, Color, int)>[
      (
        'Saved',
        Icons.bookmark_added_outlined,
        const Color(0xFFB7862B),
        _countApplicationsAtStage(0),
      ),
      (
        'Sent to PESO',
        Icons.mark_email_read_rounded,
        const Color(0xFF1F7A9C),
        _countApplicationsAtStage(1) + _countApplicationsAtStage(2),
      ),
    ];
    return Row(
      children: [
        for (var index = 0; index < summaries.length; index++) ...[
          if (index > 0) SizedBox(width: compact ? 6 : 10),
          Expanded(
            child: FadeSlideEntrance(
              delay: 50 + index * 75,
              child: _buildStatusCountCard(
                context,
                summaries[index].$1,
                summaries[index].$2,
                summaries[index].$3,
                summaries[index].$4,
                compact: compact,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStatusCountCard(
    BuildContext context,
    String label,
    IconData icon,
    Color color,
    int count, {
    required bool compact,
  }) {
    final statusColor = _statusColor(context, color);
    return AnimatedContainer(
      key: Key('tracker-count-${label.toLowerCase().replaceAll(' ', '-')}'),
      duration: _surfaceTransition(context),
      curve: Curves.easeInOutCubic,
      constraints: const BoxConstraints(minHeight: 82),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 12,
        vertical: compact ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFFCFEFD)),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: statusColor.withValues(alpha: 0.28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.04,
            ),
            blurRadius: 7,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.13),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: compact ? 14 : 16, color: statusColor),
          ),
          const SizedBox(height: 3),
          Text(
            '$count',
            style: TextStyle(
              color: _primaryText(context),
              fontSize: compact ? 15 : 17,
              height: 1,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: statusColor,
              fontSize: compact ? 11.5 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApplicationHistory(BuildContext context, bool compact) {
    final sorted = [...applications];
    if (focusedApplicationId != null) {
      sorted.sort(
        (a, b) => (a['id'] == focusedApplicationId ? -1 : 0).compareTo(
          b['id'] == focusedApplicationId ? -1 : 0,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'RECENT APPLICATIONS',
                style: TextStyle(
                  color: _secondaryText(context),
                  fontSize: 12.5,
                  letterSpacing: 0.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh saved application statuses',
              onPressed: onRefreshApplications,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (applicationsLoading) ...[
          const SizedBox(height: 4),
          const LinearProgressIndicator(minHeight: 3),
        ],
        if (applicationsError != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _panel(context, const Color(0xFFFFF8E8)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _border(context, const Color(0xFFF3D99B)),
              ),
            ),
            child: Text(
              applicationsError!,
              style: TextStyle(
                color: _statusColor(context, const Color(0xFF9A5A00)),
                fontSize: 12,
              ),
            ),
          ),
        ],
        if (sorted.isEmpty &&
            !applicationsLoading &&
            applicationsError == null) ...[
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _surface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _border(context, const Color(0xFFDDE8E2)),
              ),
            ),
            child: Text(
              'No applications are saved to your account yet. Apply from the Job Feed to start tracking.',
              style: TextStyle(color: _secondaryText(context), fontSize: 13),
            ),
          ),
        ],
        ...List.generate(sorted.length, (index) {
          final row = sorted[index];
          return FadeSlideEntrance(
            delay: 70 + (index.clamp(0, 5) * 55),
            child: _buildTrackedApplicationCard(
              context,
              row,
              index,
              compact: compact,
            ),
          );
        }),
      ],
    );
  }

  Widget _buildTrackedApplicationCard(
    BuildContext context,
    Map<String, dynamic> row,
    int index, {
    required bool compact,
  }) {
    final id = row['id']?.toString().trim() ?? '';
    final statusValue = row['status']?.toString() ?? 'submitted';
    final sentByEmail = pesoSubmissionStatusOf(row) == 'sent';
    final rawStage = _trackerStage(statusValue);
    final stage = (rawStage <= 0 && sentByEmail) ? 1 : rawStage;
    final color = _trackerColor(context, stage >= 1 ? 1 : 0);
    final title = row['jobTitle']?.toString().trim().isNotEmpty == true
        ? row['jobTitle'].toString().trim()
        : 'Saved job';
    final employer = row['employer']?.toString().trim() ?? '';
    final location = row['location']?.toString().trim() ?? '';
    final detail = [
      employer,
      location,
    ].where((part) => part.isNotEmpty).join(' • ');
    final progress = stage >= 1 ? 1.0 : 0.5;
    final statusMessage = switch (statusValue.trim().toLowerCase()) {
      'pending' ||
      'submitted' => pesoSubmissionStatusOf(row) == 'sent'
          ? 'Sent to PESO Montalban. Wait for PESO to contact you.'
          : 'Saved to your account. Send it to PESO using the button below.',
      'under_review' ||
      'in_review' ||
      'reviewing' ||
      'ongoing' ||
      'in_progress' ||
      'processing' ||
      'action_required' ||
      'needs_action' ||
      'needs_documents' => 'Sent to PESO Montalban. Wait for PESO to contact you.',
      'matched' => 'Sent to PESO Montalban. PESO matched you for this job.',
      'accepted' => 'Sent to PESO Montalban. Wait for PESO to contact you.',
      'rejected' => 'Sent to PESO Montalban. Not selected for this role.',
      _ => 'Check with PESO for the latest application status.',
    };
    final animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 650);

    return AnimatedContainer(
      key: ValueKey('tracker-application-${id.isEmpty ? index : id}'),
      duration: _surfaceTransition(context),
      curve: Curves.easeInOutCubic,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 9),
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFFCFEFD)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: id == focusedApplicationId
              ? _accent(context)
              : _border(context, const Color(0xFFDDE8E2)),
          width: id == focusedApplicationId ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.04,
            ),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _primaryText(context),
                        fontSize: compact ? 15 : 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _secondaryText(context),
                          fontSize: compact ? 12 : 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PesoStatusChip(
            key: ValueKey('tracker-status-${id.isEmpty ? index : id}'),
            label: (rawStage <= 0 && sentByEmail)
                ? 'Sent to PESO — waiting for PESO to contact you'
                : _officialApplicationStatus(statusValue),
            tone: (rawStage <= 0 && sentByEmail)
                ? PesoTone.info
                : _statusTone(statusValue),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: animationDuration,
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 5,
                backgroundColor: context.pesoBorder,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildTrackerStep(
                context,
                '1. Saved',
                stage >= 0,
                compact,
                0,
                alignLeft: true,
              ),
              _buildTrackerStep(
                context,
                '2. Sent to PESO',
                stage >= 1,
                compact,
                1,
                alignRight: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: context.pesoBorder),
          const SizedBox(height: 8),
          PesoSubmissionRow(
            application: row,
            compact: compact,
            onOpen: onSendToPeso == null || id.isEmpty
                ? null
                : () => onSendToPeso!(row),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusMessage,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _secondaryText(context),
                        fontSize: compact ? 12 : 12.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Saved: ${_applicationTimestamp(row['submittedAt'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _secondaryText(context),
                        fontSize: compact ? 11.5 : 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (showPesoChat) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: Key('application-chat-${id.isEmpty ? index : id}'),
                  onPressed: onContactPeso == null
                      ? null
                      : () => onContactPeso!(row),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 13),
                  label: const Text('Chat PESO'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _accent(context),
                    backgroundColor: context.pesoSoftGreen,
                    side: BorderSide.none,
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 8 : 11,
                      vertical: compact ? 7 : 8,
                    ),
                    textStyle: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: compact ? 11.5 : 12,
                      fontWeight: FontWeight.w700,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrackerStep(
    BuildContext context,
    String label,
    bool active,
    bool compact,
    int step, {
    bool alignLeft = false,
    bool alignRight = false,
  }) => Expanded(
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignLeft
          ? TextAlign.left
          : alignRight
          ? TextAlign.right
          : TextAlign.center,
      style: TextStyle(
        color: active ? _trackerColor(context, step) : _secondaryText(context),
        fontSize: compact ? 11 : 11.5,
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
  );

  Widget _buildDirectPesoContactCard(
    BuildContext context,
    bool compact,
  ) => Container(
    key: const Key('direct-peso-concern-card'),
    width: double.infinity,
    padding: EdgeInsets.all(compact ? 12 : 14),
    decoration: BoxDecoration(
      color: _surface(context, const Color(0xFFFCFEFD)),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _border(context, const Color(0xFFBFE4D3))),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final heading = Row(
          children: [
            Container(
              width: compact ? 38 : 42,
              height: compact ? 38 : 42,
              decoration: BoxDecoration(
                color: _accent(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.support_agent_rounded,
                color: Colors.white,
                size: 21,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Direct PESO Concern Chat',
                    style: TextStyle(
                      color: _primaryText(context),
                      fontSize: compact ? 12 : 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'May tanong o concern sa application? Mag-message sa PESO.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _secondaryText(context),
                      fontSize: compact ? 11.5 : 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final button = FilledButton.icon(
          key: const Key('direct-peso-chat'),
          onPressed: onContactPeso == null ? null : () => onContactPeso!(null),
          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15),
          label: const Text('Chat PESO'),
          style: FilledButton.styleFrom(
            backgroundColor: _accent(context),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [heading, const SizedBox(height: 10), button],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            const SizedBox(width: 12),
            button,
          ],
        );
      },
    ),
  );

  Widget _buildRecommendationCard(
    BuildContext context,
    Map<String, dynamic> data, {
    required bool compact,
  }) {
    final answers = data['answers'] is Map
        ? Map<String, dynamic>.from(data['answers'] as Map)
        : <String, dynamic>{};
    final submittedAt = data['submittedAt']?.toString();
    final rawStatus =
        data['applicationStatus']?.toString().toLowerCase() ?? 'submitted';
    final officialStatus = switch (rawStatus) {
      'reviewing' || 'under_review' || 'in_review' => 'Sent to PESO — waiting for PESO to contact you',
      'qualified' || 'approved' => 'Sent to PESO — matched by PESO',
      'accepted' => 'Sent to PESO — waiting for PESO to contact you',
      'declined' || 'rejected' || 'not_qualified' => 'Sent to PESO — not selected',
      'needs_action' ||
      'action_required' ||
      'needs_documents' => 'Sent to PESO — waiting for PESO to contact you',
      _ => 'Saved — not yet sent to PESO',
    };
    return AnimatedContainer(
      key: const ValueKey('career-outcome-recommended'),
      duration: _surfaceTransition(context),
      curve: Curves.easeInOutCubic,
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(compact ? 14 : 16),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFFCFEFD)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(context, const Color(0xFFCDE6D7))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.04,
            ),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.pesoSoftGreen,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.verified_outlined,
                  color: _statusColor(context, const Color(0xFF168456)),
                  size: 20,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI-GUIDED RECOMMENDATION',
                      style: TextStyle(
                        color: _statusColor(context, const Color(0xFF168456)),
                        fontWeight: FontWeight.w900,
                        fontSize: 11.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${data['job'] ?? 'Career option'} @ ${data['company'] ?? 'PESO career guidance'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 15,
                        fontWeight: FontWeight.w800,
                        color: _primaryText(context),
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _outcomeBadge(
                'NOT A HIRING DECISION',
                _statusColor(context, const Color(0xFF168456)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (data['applicationSubmitted'] == true) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: _panel(context, const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _border(context, const Color(0xFFD8E8FB)),
                ),
              ),
              child: Text(
                'Application: $officialStatus',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _statusColor(context, const Color(0xFF1D4ED8)),
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 9),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: _panel(context, const Color(0xFFF2F8F4)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['message']?.toString() ?? 'This AI-guided report is for career planning. PESO or the employer makes official screening and hiring decisions.',
                  style: TextStyle(
                    color: _primaryText(context),
                    fontSize: compact ? 12.5 : 13,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'This is guidance only, not a hiring decision.',
                  style: TextStyle(
                    color: _secondaryText(context),
                    fontSize: compact ? 11.5 : 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (answers.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: answers.entries
                  .map(
                    (entry) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _panel(context, const Color(0xFFF5FAF7)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _border(context, const Color(0xFFDDEDE4)),
                        ),
                      ),
                      child: Text(
                        '${_labelFor(entry.key)}: ${entry.value}',
                        style: TextStyle(
                          color: _statusColor(context, const Color(0xFF006D37)),
                          fontWeight: FontWeight.w700,
                          fontSize: compact ? 11.5 : 12,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            padding: EdgeInsets.all(compact ? 11 : 13),
            decoration: BoxDecoration(
              color: _panel(context, const Color(0xFFF2F7FC)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _border(context, const Color(0xFFDCE9F5)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Next steps',
                  style: TextStyle(
                    color: _statusColor(context, const Color(0xFF245374)),
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '1. Wait for a call or message from PESO Montalban.\n'
                  '2. Bring your resume, valid ID and any required certificates.\n'
                  '3. Report to the PESO Montalban office when scheduled.',
                  style: TextStyle(
                    color: _statusColor(context, const Color(0xFF245374)),
                    fontSize: compact ? 12 : 12.5,
                    height: 1.4,
                  ),
                ),
                if (submittedAt != null && submittedAt.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    'Saved: $submittedAt',
                    style: TextStyle(
                      color: _statusColor(context, const Color(0xFF245374)),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _labelFor(String key) {
    switch (key) {
      case 'experience':
        return 'Experience';
      case 'availability':
        return 'Start';
      case 'willingToWork':
        return 'Willing to work';
      case 'interviewWilling':
        return 'Interview';
      case 'driverLicense':
        return 'Driver license';
      case 'certificate':
        return 'Certificate';
      case 'education':
        return 'Education';
      case 'computerSkills':
        return 'Computer skills';
      default:
        return key;
    }
  }
}
