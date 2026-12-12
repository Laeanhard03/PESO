import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/qualification_decision.dart';
import 'package:peso_prototype/peso_ui/User/qualification_decision_panel.dart';

Map<String, String> _mrq({
  String experience = '1–2 years',
  String skills = 'I know the basics',
  Map<String, String> extra = const {},
}) {
  final answers = <String, String>{
    'experience': experience,
    'workLocation': 'Yes, I can commute',
    'availability': 'Immediately',
    'schedule': 'Regular daytime',
    'skills': skills,
    'interview': 'Yes',
    'support': 'Skills training',
    'preference': 'Stable hours',
    'roleRequirements': 'Yes, and I understand them',
    'workArrangement': 'Full-time on-site',
    ...extra,
  };
  // Job-specific questions replace general ones; keep exactly 10.
  while (answers.length > 10) {
    answers.remove(answers.keys.firstWhere((key) => key == 'workArrangement' ||
        key == 'roleRequirements'));
  }
  return answers;
}

Map<String, dynamic> _report(num score, {Map<String, String>? answers}) =>
    <String, dynamic>{
      'status': 'readiness',
      'jobId': 'job-1',
      'aiMatchingStatus': 'ready',
      'modelMatch': <String, dynamic>{
        'score': score,
        'confidence': 'medium',
        'assessmentBasis': 'role_attributed_requirements',
        'roleCriteriaCount': 3,
        'missingMandatory': ['TESDA NC II'],
      },
      'answers': answers ?? <String, String>{},
    };

void main() {
  test('50% and up is pre-vetted; below 50% opens the MRQ appeal', () {
    expect(qualificationStageFor(_report(50)), QualificationStage.preVetted);
    expect(qualificationStageFor(_report(87.6)), QualificationStage.preVetted);
    expect(qualificationStageFor(_report(49.4)), QualificationStage.appealOpen);
    expect(
      qualificationStageFor({'aiMatchingStatus': 'unavailable'}),
      QualificationStage.unavailable,
    );
    expect(qualificationScore({'score': 49.5}), 50);
    expect(qualificationScore({'score': 0}), 1);
    expect(qualificationScore({'score': 140}), 100);
  });

  test('appeal passes with related experience or training', () {
    expect(
      qualificationStageFor(_report(30, answers: _mrq())),
      QualificationStage.appealPassed,
    );
    expect(
      qualificationStageFor(
        _report(
          30,
          answers: _mrq(
            experience: 'Just starting',
            skills: 'I have practiced in training or school',
          ),
        ),
      ),
      QualificationStage.appealPassed,
    );
  });

  test('appeal fails without related background or a needed license', () {
    final noBackground = _mrq(experience: 'Just starting');
    expect(mrqAppealGaps(noBackground), hasLength(1));
    expect(
      qualificationStageFor(_report(30, answers: noBackground)),
      QualificationStage.actionPlan,
    );
    final noLicense = _mrq(extra: {'driverLicense': 'Student permit'});
    expect(mrqAppealPasses(noLicense), isFalse);
    final noCertificate = _mrq(extra: {'certificate': 'In progress'});
    expect(mrqAppealPasses(noCertificate), isFalse);
  });

  test('action plan uses the AI explanation and the flagged requirements', () {
    final report = _report(30, answers: _mrq(experience: 'Just starting'));
    report['mrqGuidance'] = {
      'improvements': ['Practice the core tasks.'],
      'nextSteps': ['Contact PESO.'],
    };
    final plan = buildQualificationActionPlan(
      report,
      feedback: {
        'feedback': {'explanation': 'Gemini summary.'},
        'recommendations': [
          {'jobId': 'job-2', 'title': 'Encoder', 'company': 'ABC'},
        ],
      },
    );
    expect(plan['summary'], 'Gemini summary.');
    expect(plan['source'], 'gemini');
    expect(
      plan['steps'],
      contains('Prepare proof of this requirement: TESDA NC II'),
    );
    expect(plan['steps'], contains('Practice the core tasks.'));
    expect((plan['relatedJobs'] as List).single['title'], 'Encoder');
    final offline = buildQualificationActionPlan(report);
    expect(offline['source'], 'standard');
    expect(offline['steps'], isNotEmpty);
  });

  test('matching jobs are listed by % with the 50% label', () {
    final matches = qualificationMatches({
      'results': [
        {'jobId': 'a', 'title': 'Cashier', 'score': 42},
        {'jobId': 'b', 'title': 'Encoder', 'score': 71.2},
        {'jobId': 'c', 'title': 'No score'},
        {'jobId': 'b', 'title': 'Duplicate', 'score': 10},
      ],
    });
    expect(matches.map((m) => m['jobId']), ['b', 'a']);
    expect(matches.first['score'], 71);
    expect(matches.first['preVetted'], isTrue);
    expect(matches.last['preVetted'], isFalse);
    expect(qualificationMatches(null), isEmpty);
  });

  testWidgets('panel shows the %, the stage and the appeal button', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QualificationDecisionPanel(
              report: _report(42),
              onAnswerAppeal: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('42%'), findsOneWidget);
    expect(find.textContaining('MRQ APPEAL AVAILABLE'), findsOneWidget);
    await tester.tap(find.byKey(const Key('answer-mrq-appeal')));
    expect(tapped, isTrue);

    final failed = _report(42, answers: _mrq(experience: 'Just starting'));
    failed['actionPlan'] = buildQualificationActionPlan(failed);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QualificationDecisionPanel(report: failed),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('qualification-action-plan')), findsOneWidget);
    expect(find.byKey(const Key('answer-mrq-appeal')), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QualificationDecisionPanel(report: _report(64))),
      ),
    );
    expect(find.text('PRE-VETTED'), findsOneWidget);
  });
}
