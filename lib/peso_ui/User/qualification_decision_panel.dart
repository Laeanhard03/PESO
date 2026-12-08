import 'package:flutter/material.dart';

import '../../peso_logic/qualification_decision.dart';
import '../Reusable_Designs/peso_theme.dart';

const _green = Color(0xFF006D37);
const _greenSoft = Color(0xFFE8F4EB);
const _amber = Color(0xFF79500E);
const _amberSoft = Color(0xFFFFF4DF);
const _blue = Color(0xFF245374);
const _blueSoft = Color(0xFFE9F2F8);

Color _shade(BuildContext context, Color light) => context.isPesoDark
    ? Color.lerp(light, Colors.white, 0.42)!
    : light;

/// Score %, the 50% rule result, the MRQ appeal button and the AI action plan
/// for one evaluated job. Shown inside each readiness card.
class QualificationDecisionPanel extends StatelessWidget {
  const QualificationDecisionPanel({
    super.key,
    required this.report,
    this.onAnswerAppeal,
    this.appealBusy = false,
  });

  final Map<String, dynamic> report;
  final VoidCallback? onAnswerAppeal;
  final bool appealBusy;

  @override
  Widget build(BuildContext context) {
    final stage = qualificationStageFor(report);
    if (stage == QualificationStage.unavailable) return const SizedBox.shrink();
    final score = qualificationScore(report['modelMatch'])!;
    final confirm = qualificationNeedsConfirmation(report['modelMatch']);

    final (String badge, String text, Color tone, Color soft) = switch (stage) {
      QualificationStage.preVetted => (
        'PRE-VETTED',
        'You meet the 50% match level for this job. PESO will confirm the '
            'exact qualifications.',
        _green,
        _greenSoft,
      ),
      QualificationStage.appealPassed => (
        'PRE-VETTED THROUGH MRQ APPEAL',
        'Your match is below 50%, but your MRQ answers show related '
            'experience or training. PESO will confirm them.',
        _green,
        _greenSoft,
      ),
      QualificationStage.appealOpen => (
        'BELOW 50% — MRQ APPEAL AVAILABLE',
        'Your saved NSRP Form and resume match less than 50% of this job. '
            'Answer the 10 MRQ questions to appeal. You can still apply.',
        _amber,
        _amberSoft,
      ),
      _ => (
        'BELOW 50% — AI ACTION PLAN',
        'Your MRQ appeal did not meet the rule yet. Follow the action plan '
            'below, then check this job again. You can still apply.',
        _blue,
        _blueSoft,
      ),
    };
    final foreground = _shade(context, tone);
    final background = context.isPesoDark ? context.pesoRaisedSurface : soft;

    return Container(
      key: const Key('qualification-decision-panel'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: foreground.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _ScoreRing(score: score, color: foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      badge,
                      key: const Key('qualification-stage-badge'),
                      style: TextStyle(
                        color: foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      text,
                      style: TextStyle(
                        color: context.isPesoDark
                            ? context.pesoTextPrimary
                            : const Color(0xFF1F2D27),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (confirm) ...[
            const SizedBox(height: 8),
            Text(
              'The job post or your profile has limited details, so PESO must '
              'confirm this percentage.',
              style: TextStyle(
                color: context.isPesoDark
                    ? context.pesoTextSecondary
                    : const Color(0xFF55655D),
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Based on your saved NSRP Form 1 and resume. Decision support only, '
            'not a hiring decision.',
            style: TextStyle(
              color: context.isPesoDark
                  ? context.pesoTextSecondary
                  : const Color(0xFF55655D),
              fontSize: 11.5,
            ),
          ),
          if (stage == QualificationStage.appealOpen &&
              onAnswerAppeal != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('answer-mrq-appeal'),
                onPressed: appealBusy ? null : onAnswerAppeal,
                icon: appealBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : const Icon(Icons.how_to_reg_outlined, size: 20),
                label: Text(
                  appealBusy ? 'Checking your appeal…' : 'Answer the MRQ appeal',
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
          if (stage == QualificationStage.actionPlan &&
              report['actionPlan'] is Map)
            _ActionPlan(
              plan: Map<String, dynamic>.from(report['actionPlan'] as Map),
            ),
        ],
      ),
    );
  }
}

class _ScoreRing extends StatelessWidget {
  const _ScoreRing({required this.score, required this.color});

  final int score;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$score percent match',
      child: SizedBox(
        width: 58,
        height: 58,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: score / 100,
                strokeWidth: 5,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            ExcludeSemantics(
              child: Text(
                '$score%',
                key: const Key('qualification-score'),
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionPlan extends StatelessWidget {
  const _ActionPlan({required this.plan});

  final Map<String, dynamic> plan;

  @override
  Widget build(BuildContext context) {
    final summary = plan['summary']?.toString().trim() ?? '';
    final steps = (plan['steps'] is List ? plan['steps'] as List : const [])
        .map((item) => item.toString())
        .toList();
    final related = (plan['relatedJobs'] is List
            ? plan['relatedJobs'] as List
            : const [])
        .whereType<Map>()
        .toList();
    final body = TextStyle(
      color: context.isPesoDark
          ? context.pesoTextPrimary
          : const Color(0xFF1F2D27),
      fontSize: 13,
      height: 1.45,
    );
    return Padding(
      key: const Key('qualification-action-plan'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AI ACTION PLAN',
            style: TextStyle(
              color: _shade(context, _blue),
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.3,
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(summary, style: body),
          ],
          const SizedBox(height: 6),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${i + 1}. ${steps[i]}', style: body),
            ),
          if (related.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Related openings you may match better:',
              style: body.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final job in related)
              Text(
                '• ${job['title']}${(job['company'] ?? '').toString().isEmpty ? '' : ' — ${job['company']}'}',
                style: body,
              ),
          ],
          if (plan['source'] == 'gemini') ...[
            const SizedBox(height: 6),
            Text(
              'Summary written by Gemini from your saved job check.',
              style: TextStyle(
                color: context.isPesoDark
                    ? context.pesoTextSecondary
                    : const Color(0xFF55655D),
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

