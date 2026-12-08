/// Qualification rule shown in the Qualification Results section.
///
/// * 50% and up from the trained Go (mini_ai) score → pre-vetted.
/// * Below 50% → the applicant may answer the 10 MRQ questions as an appeal.
///   The appeal passes when the answers state related experience or training
///   and any license/certificate the job asks about.
/// * Appeal not passed → AI action plan.
///
/// The Go score is never changed here, and the MRQ answers are never sent to
/// the model: the appeal result is a separate, labelled decision. It is
/// decision support for PESO, not a hiring decision.
library;

/// The score at or above which an applicant is pre-vetted.
const int preVettedScore = 50;

enum QualificationStage {
  /// No usable Go score for this job yet.
  unavailable,

  /// Score of 50% or more.
  preVetted,

  /// Below 50% and the MRQ appeal has not been answered yet.
  appealOpen,

  /// Below 50%, but the MRQ appeal answers met the rule.
  appealPassed,

  /// Below 50% and the appeal did not pass: show the AI action plan.
  actionPlan,
}

/// The Go score as a whole percentage (0–100), or null if there is none.
int? qualificationScore(Object? modelMatch) {
  if (modelMatch is! Map) return null;
  final raw = modelMatch['score'];
  final value = raw is num ? raw : num.tryParse(raw?.toString() ?? '');
  if (value == null || value.isNaN) return null;
  // Shown to applicants as a 1–100% fit; even an unrelated job shows 1%.
  return value.clamp(1, 100).round();
}

/// True when the Go model itself flagged that the job post or the profile
/// lacked detail. The % is still shown, with a reminder that PESO confirms it.
bool qualificationNeedsConfirmation(Object? modelMatch) {
  if (modelMatch is! Map) return false;
  final roleCriteria =
      modelMatch['assessmentBasis'] == 'role_attributed_requirements' &&
      (num.tryParse(modelMatch['roleCriteriaCount'].toString()) ?? 0) > 0;
  final confidence = modelMatch['confidence']?.toString() ?? '';
  return !roleCriteria || !(confidence == 'medium' || confidence == 'moderate');
}

const _relatedExperience = <String>{
  '1–2 years',
  '3–5 years',
  'More than 5 years',
};
const _relatedTasks = <String>{
  'I have performed them at work',
  'I have practiced in training or school',
};
const _drivingLicenses = <String>{
  'Professional license',
  'Non-professional license',
};

/// Why an MRQ appeal did not pass (empty when it passed). The questions about
/// a driving license or certificate are asked only when the job needs them.
List<String> mrqAppealGaps(Map<String, dynamic> answers) {
  final gaps = <String>[];
  final experience = answers['experience']?.toString() ?? '';
  final tasks = answers['skills']?.toString() ?? '';
  if (!_relatedExperience.contains(experience) &&
      !_relatedTasks.contains(tasks)) {
    gaps.add(
      'Build related experience or training for the main tasks of this job.',
    );
  }
  if (answers.containsKey('driverLicense') &&
      !_drivingLicenses.contains(answers['driverLicense']?.toString())) {
    gaps.add('Get the driving license class this job needs.');
  }
  if (answers.containsKey('certificate') &&
      answers['certificate']?.toString() != 'Yes, current') {
    gaps.add(
      'Get the certificate, NC qualification or license this job asks for.',
    );
  }
  return gaps;
}

bool mrqAppealPasses(Map<String, dynamic> answers) =>
    answers.length >= 10 && mrqAppealGaps(answers).isEmpty;

/// Where a saved readiness report stands under the 50% rule.
QualificationStage qualificationStageFor(Map<String, dynamic> report) {
  if (report['aiMatchingStatus'] != 'ready') {
    return QualificationStage.unavailable;
  }
  final score = qualificationScore(report['modelMatch']);
  if (score == null) return QualificationStage.unavailable;
  if (score >= preVettedScore) return QualificationStage.preVetted;
  final answers = report['answers'];
  if (answers is! Map || answers.length < 10) {
    return QualificationStage.appealOpen;
  }
  return mrqAppealPasses(Map<String, dynamic>.from(answers))
      ? QualificationStage.appealPassed
      : QualificationStage.actionPlan;
}

List<String> _texts(Object? value, {int max = 6}) => (value is List
        ? value
        : const [])
    .map((item) => item?.toString().trim() ?? '')
    .where((item) => item.isNotEmpty)
    .take(max)
    .toList(growable: false);

/// The AI action plan for an appeal that did not pass. Built from the Gemini
/// explanation of the Go result (when available), the requirements the Go
/// model flagged, the appeal gaps, the MRQ guidance and the related openings
/// the Go model ranked. Nothing is invented.
Map<String, dynamic> buildQualificationActionPlan(
  Map<String, dynamic> report, {
  Map<String, dynamic>? feedback,
}) {
  final answers = report['answers'] is Map
      ? Map<String, dynamic>.from(report['answers'] as Map)
      : <String, dynamic>{};
  final model = report['modelMatch'] is Map
      ? report['modelMatch'] as Map
      : const {};
  final guidance = report['mrqGuidance'] is Map
      ? report['mrqGuidance'] as Map
      : const {};
  final explanation = feedback?['feedback'] is Map
      ? (feedback!['feedback'] as Map)['explanation']?.toString().trim() ?? ''
      : '';
  final related = feedback?['recommendations'] is List
      ? (feedback!['recommendations'] as List)
            .whereType<Map>()
            .map(
              (job) => <String, String>{
                'jobId': job['jobId']?.toString() ?? '',
                'title': job['title']?.toString() ?? 'Related job',
                'company': job['company']?.toString() ?? '',
              },
            )
            .take(3)
            .toList()
      : <Map<String, String>>[];

  final steps = <String>[
    ...mrqAppealGaps(answers),
    ..._texts(model['missingMandatory'], max: 4).map(
      (item) => 'Prepare proof of this requirement: $item',
    ),
    ..._texts(guidance['improvements'], max: 3),
    ..._texts(guidance['nextSteps'], max: 3),
    'Update your NSRP Form or resume when you finish a training or get a '
        'certificate, then check this job again.',
  ];
  final seen = <String>{};
  return <String, dynamic>{
    'summary': explanation,
    'steps': steps.where(seen.add).take(8).toList(),
    'relatedJobs': related,
    'source': explanation.isNotEmpty ? 'gemini' : 'standard',
    'createdAt': DateTime.now().toUtc().toIso8601String(),
  };
}

/// Jobs ranked by the Go model, with a % score, for the Qualification section.
/// Only real scored rows are kept; the highest score comes first.
List<Map<String, dynamic>> qualificationMatches(
  Object? careerRecommendations, {
  int limit = 8,
}) {
  if (careerRecommendations is! Map) return const <Map<String, dynamic>>[];
  final rows = careerRecommendations['results'];
  if (rows is! List) return const <Map<String, dynamic>>[];
  final matches = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final row in rows.whereType<Map>()) {
    final id = row['jobId']?.toString() ?? '';
    final score = qualificationScore(row);
    if (id.isEmpty || score == null || !seen.add(id)) continue;
    final reasons = row['matchReasons'] is Map
        ? Map<String, dynamic>.from(row['matchReasons'] as Map)
        : const <String, dynamic>{};
    List<String> names(Object? value) => value is List
        ? value.map((item) => item.toString()).where((item) => item.isNotEmpty).toList()
        : const <String>[];
    final preferred = names(reasons['preferredOccupations']);
    final checked = names(reasons['checkedSkills']);
    matches.add(<String, dynamic>{
      'jobId': id,
      'title': row['title']?.toString() ?? 'Job opening',
      'company': row['company']?.toString() ?? '',
      'score': score,
      'preVetted': score >= preVettedScore,
      'preferredOccupations': preferred,
      'checkedSkills': checked,
      // Job Feed "Match": a preferred occupation, a ticked part VII skill,
      // or 50% and up. Older rankings without the flag use the 50% rule.
      'inMatchFeed': row['inMatchFeed'] is bool
          ? row['inMatchFeed'] as bool
          : score >= preVettedScore,
    });
  }
  matches.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
  return matches.take(limit).toList(growable: false);
}
