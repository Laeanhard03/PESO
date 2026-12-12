import 'registration_identity_merge.dart';

/// Turns the server resume reader's output (POST /api/ai/profile,
/// `persist: false`) into suggestions for the NSRP Form 1 page.
///
/// Everything here is a suggestion: the React form fills only EMPTY fields,
/// marks each one as resume-filled, and the applicant must review them before
/// the form can be saved. Nothing is guessed that the reader did not return.

String _text(Object? value) =>
    (value ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();

List<String> _list(Object? value, {int max = 10}) {
  if (value is! List) return const <String>[];
  return value
      .map(_text)
      .where((item) => item.isNotEmpty)
      .take(max)
      .toList(growable: false);
}

/// True when the reader found real content in the resume. The server always
/// fills `fullName` and `email` from the account, so those do not count.
bool resumeHasReadableFacts(Map<String, dynamic> extracted) {
  return _text(extracted['phoneNumber']).isNotEmpty ||
      _text(extracted['professionalTitle']).isNotEmpty ||
      _text(extracted['address']).isNotEmpty ||
      _text(extracted['city']).isNotEmpty ||
      _text(extracted['dateOfBirth']).isNotEmpty ||
      _text(extracted['sex']).isNotEmpty ||
      _text(extracted['religion']).isNotEmpty ||
      _text(extracted['placeOfBirth']).isNotEmpty ||
      _text(extracted['height']).isNotEmpty ||
      _text(extracted['civilStatus']).isNotEmpty ||
      _list(extracted['skills']).isNotEmpty ||
      _list(extracted['education']).isNotEmpty ||
      _list(extracted['employmentHistory']).isNotEmpty ||
      _list(extracted['certifications']).isNotEmpty;
}

/// A local re-read must not erase editable profile fields it could not find.
Map<String, dynamic> preserveEditableProfileFieldsOnEmptyExtraction({
  required Map<String, dynamic> extracted,
  required Map<String, dynamic> existing,
}) {
  final merged = Map<String, dynamic>.from(extracted);
  for (final key in const ['professionalTitle', 'bilingualBio']) {
    if (_text(merged[key]).isEmpty && _text(existing[key]).isNotEmpty) {
      merged[key] = existing[key];
    }
  }
  if (_list(merged['skills']).isEmpty && _list(existing['skills']).isNotEmpty) {
    merged['skills'] = existing['skills'];
  }
  return merged;
}

// Same wording as react_workspace/src/applicantEssentials.js.
const _educationRank = <String>[
  'Elementary',
  'Junior High School',
  'Senior High School',
  'Technical / Vocational',
  'College Undergraduate',
  'College Graduate',
  'Postgraduate',
];

/// The highest schooling clearly stated in the reader's education lines, or
/// '' when the lines do not say it plainly.
String highestEducationChoice(List<String> education) {
  var best = -1;
  for (final raw in education) {
    final line = raw.toLowerCase();
    var rank = -1;
    if (RegExp(
      r'(master|doctor|\bph\.?d|\bmba\b|postgraduate|graduate studies)',
    ).hasMatch(line)) {
      rank = 6;
    } else if (RegExp(
      r'(bachelor|college|university|\bb\.\s?s\.?|\bbs[a-z]{0,4}\b|\bb\.\s?a\.?|\bab\b)',
    ).hasMatch(line)) {
      final unfinished = RegExp(
        r'(undergrad|units|on-?going|ongoing|present|currently|not completed|level)',
      ).hasMatch(line);
      rank = unfinished ? 4 : 5;
    } else if (RegExp(r'\b(tesda|vocational|nc ?(i{1,3}|iv)|technical)\b')
        .hasMatch(line)) {
      rank = 3;
    } else if (RegExp(r'\b(senior high|grade 12|shs)\b').hasMatch(line)) {
      rank = 2;
    } else if (RegExp(r'\b(junior high|high school|secondary)\b')
        .hasMatch(line)) {
      rank = 1;
    } else if (RegExp(r'\b(elementary|grade school|primary)\b')
        .hasMatch(line)) {
      rank = 0;
    }
    if (rank > best) best = rank;
  }
  return best < 0 ? '' : _educationRank[best];
}

/// A real birth date (YYYY-MM-DD) for an applicant aged 14–100, or ''.
String resumeBirthDate(Object? value, {DateTime? today}) {
  final text = _text(value);
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return '';
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  // DateTime rolls over invalid dates (e.g. Feb 30); reject those.
  if (date.year != year || date.month != month || date.day != day) return '';
  final now = today ?? DateTime.now();
  final age =
      now.year -
      year -
      ((now.month < month || (now.month == month && now.day < day)) ? 1 : 0);
  return age >= 14 && age <= 100 ? text : '';
}

/// "Male"/"Female" only when the resume itself has an explicit Sex/Gender
/// label: either the server-verified evidence or the reader's quoted line.
/// Never inferred from a name, photo or pronoun.
String resumeStatedSex(Map<String, dynamic> extracted) {
  final verified = verifiedResumeSex(extracted);
  if (verified == 'Male' || verified == 'Female') return verified!;
  final claimed = _text(extracted['sex']);
  final quoted = explicitResumeSex(_text(extracted['sexSourceQuote']));
  if ((quoted == 'Male' || quoted == 'Female') &&
      quoted!.toLowerCase() == claimed.toLowerCase()) {
    return quoted;
  }
  return '';
}

/// First, middle and last name as written on the resume. Uses the reader's
/// own split when it gave one, otherwise splits the full name. Returns
/// nothing when the name came from the account rather than the resume.
Map<String, String> resumeNameParts(Map<String, dynamic> extracted) {
  final result = <String, String>{};
  final explicit = <String, String>{
    for (final key in const ['firstName', 'middleName', 'lastName'])
      key: _text(extracted[key]),
  };
  if (explicit['firstName']!.isNotEmpty || explicit['lastName']!.isNotEmpty) {
    explicit.forEach((key, value) {
      if (value.isNotEmpty && value.length <= 80) result[key] = value;
    });
    return result;
  }
  if (extracted['fullNameFromAccount'] == true) return result;
  final name = _text(extracted['fullName']);
  if (name.isEmpty) return result;
  final parts = splitResumeFullName(name);
  for (final key in const ['firstName', 'middleName', 'lastName']) {
    final value = (parts[key] ?? '').trim();
    if (value.isNotEmpty) result[key] = value;
  }
  return result;
}

/// Height for the NSRP form in feet, from "160 cm", "1.60 m" or "5'4\"" /
/// "5 ft 4 in". '' when not stated or not believable.
String resumeHeight(Object? value) {
  final text = _text(value).toLowerCase();
  if (text.isEmpty) return '';
  double? cm;
  final feetMatch = RegExp(r"(\d)\s*(?:'|ft|feet|foot)\s*(\d{1,2}(?:\.\d+)?)?")
      .firstMatch(text);
  final metres = RegExp(r'(\d(?:\.\d{1,2}))\s*m\b').firstMatch(text);
  final centimetres = RegExp(r'(\d{2,3}(?:\.\d)?)\s*(?:cm|centimet)')
      .firstMatch(text);
  if (centimetres != null) {
    cm = double.parse(centimetres.group(1)!);
  } else if (metres != null) {
    cm = double.parse(metres.group(1)!) * 100;
  } else if (feetMatch != null) {
    final inches = double.tryParse(feetMatch.group(2) ?? '') ?? 0;
    cm = (int.parse(feetMatch.group(1)!) * 12 + inches) * 2.54;
  } else {
    final bare = double.tryParse(text.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (bare != null && bare >= 100 && bare <= 230) cm = bare;
  }
  if (cm == null || cm < 100 || cm > 230) return '';
  final totalInches = (cm / 2.54).round();
  final heightFeet = totalInches ~/ 12;
  final inches = totalInches % 12;
  return '$heightFeet ft $inches in';
}

/// One of the NSRP civil status boxes, only when the resume states it.
String resumeCivilStatus(Object? value) {
  final text = _text(value)
      .toLowerCase()
      .replaceFirst(RegExp(r'^(?:civil|marital) status\s*:\s*'), '')
      .replaceFirst(RegExp(r'[.!]+$'), '')
      .trim();
  if (text.isEmpty) return '';
  return switch (text) {
    'widow' || 'widowed' || 'widower' || 'widow/widower' => 'Widowed',
    'married' => 'Married',
    'single' => 'Single',
    _ => '',
  };
}

/// Suggestions for the React NSRP form (`autofill` in the `nsrp-prefill`
/// message). `source` says which resume was read: resume_upload or
/// resume_builder.
Map<String, dynamic> buildNsrpAutofill(
  Map<String, dynamic> extracted, {
  required String source,
}) {
  final fields = <String, String>{}..addAll(resumeNameParts(extracted));
  void put(String key, Object? value) {
    final text = _text(value);
    if (text.isNotEmpty) fields[key] = text;
  }

  put('email', extracted['email']);
  put('phone', extracted['phoneNumber']);
  put('address', extracted['address']);
  put('city', extracted['city']);
  put('preferredOccupation', extracted['professionalTitle']);

  // Personal details, only when written on the resume.
  final personal = <String, String>{};
  final birthDate = resumeBirthDate(extracted['dateOfBirth']);
  if (birthDate.isNotEmpty) personal['dateOfBirth'] = birthDate;
  final sex = resumeStatedSex(extracted);
  if (sex.isNotEmpty) personal['sex'] = sex;
  final religion = _text(extracted['religion']);
  if (religion.isNotEmpty && religion.length <= 80) {
    personal['religion'] = religion;
  }
  final placeOfBirth = _text(extracted['placeOfBirth']);
  if (placeOfBirth.isNotEmpty) personal['placeOfBirth'] = placeOfBirth;
  final height = resumeHeight(extracted['height']);
  if (height.isNotEmpty) personal['height'] = height;
  final civilStatus = resumeCivilStatus(extracted['civilStatus']);
  if (civilStatus.isNotEmpty) personal['civilStatus'] = civilStatus;

  final education = _list(extracted['education'], max: 4);
  final work = _list(extracted['employmentHistory'], max: 3);
  final skills = _list(extracted['skills']);
  final certifications = _list(extracted['certifications'], max: 5);

  final essentials = <String, String>{};
  final educationChoice = highestEducationChoice(education);
  if (educationChoice.isNotEmpty) essentials['education'] = educationChoice;
  if (work.isNotEmpty) essentials['experience'] = 'Has work experience';
  if (skills.isNotEmpty) {
    essentials['skillsStage'] = 'Has skills or training to list';
    essentials['skills'] = skills.join(', ');
  }

  return <String, dynamic>{
    'source': source,
    'fields': fields,
    'personal': personal,
    'education': education,
    'work': work,
    'skills': skills,
    'certifications': certifications,
    'essentials': essentials,
  };
}

/// True when the suggestions contain anything to fill in.
bool autofillHasValues(Map<String, dynamic> autofill) {
  bool notEmpty(Object? value) =>
      (value is Map && value.isNotEmpty) || (value is List && value.isNotEmpty);
  return notEmpty(autofill['fields']) ||
      notEmpty(autofill['personal']) ||
      notEmpty(autofill['education']) ||
      notEmpty(autofill['work']) ||
      notEmpty(autofill['skills']) ||
      notEmpty(autofill['essentials']);
}
