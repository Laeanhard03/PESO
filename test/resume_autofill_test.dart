import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/resume_autofill.dart';

void main() {
  test('an empty or account-only reading counts as unreadable', () {
    // The server always fills fullName and email from the account.
    expect(
      resumeHasReadableFacts({'fullName': 'Juan Cruz', 'email': 'j@x.ph'}),
      isFalse,
    );
    expect(resumeHasReadableFacts(const <String, dynamic>{}), isFalse);
    expect(
      resumeHasReadableFacts({
        'skills': ['Carpentry'],
      }),
      isTrue,
    );
    expect(
      resumeHasReadableFacts({'placeOfBirth': 'Rodriguez, Rizal'}),
      isTrue,
    );
    expect(resumeHasReadableFacts({'sex': 'Female'}), isTrue);
  });

  test('resume facts become NSRP suggestions without guessing', () {
    final autofill = buildNsrpAutofill({
      'fullName': 'Dela Cruz, Juan Santos',
      'phoneNumber': '0917 000 0000',
      'address': '12 Mabini St., Balite',
      'city': 'Rodriguez, Rizal',
      'professionalTitle': 'Cashier',
      'education': ['BS Accountancy, ABC College, 2019', 'Senior High School'],
      'employmentHistory': ['Cashier, Sample Mart (2019-2022)'],
      'skills': ['Cash handling', 'MS Excel'],
    }, source: 'resume_upload');

    final fields = autofill['fields'] as Map<String, String>;
    expect(fields['lastName'], 'Dela Cruz');
    expect(fields['firstName'], 'Juan');
    expect(fields['middleName'], 'Santos');
    expect(fields['phone'], '0917 000 0000');
    expect(fields['address'], '12 Mabini St., Balite');
    expect(fields['city'], 'Rodriguez, Rizal');
    expect(fields['preferredOccupation'], 'Cashier');
    expect(autofill['work'], ['Cashier, Sample Mart (2019-2022)']);
    final essentials = autofill['essentials'] as Map<String, String>;
    expect(essentials['education'], 'College Graduate');
    expect(essentials['experience'], 'Has work experience');
    expect(essentials['skills'], 'Cash handling, MS Excel');
    expect(autofillHasValues(autofill), isTrue);
  });

  test('education level is only set when the resume states it plainly', () {
    expect(
      highestEducationChoice(['Bachelor of Science in IT (undergraduate)']),
      'College Undergraduate',
    );
    expect(
      highestEducationChoice(['TESDA NC II Cookery']),
      'Technical / Vocational',
    );
    expect(highestEducationChoice(['Leadership seminar']), '');
    expect(highestEducationChoice(const <String>[]), '');
  });

  test('nothing to suggest when the reading found nothing', () {
    final autofill = buildNsrpAutofill(
      const <String, dynamic>{},
      source: 'resume_builder',
    );
    expect(autofillHasValues(autofill), isFalse);
  });

  test('empty local extraction keeps previously editable profile details', () {
    final merged = preserveEditableProfileFieldsOnEmptyExtraction(
      extracted: {
        'professionalTitle': '',
        'skills': <String>[],
        'bilingualBio': '',
      },
      existing: {
        'professionalTitle': 'Carpenter',
        'skills': ['Cabinet making'],
        'bilingualBio': 'Experienced carpenter.',
      },
    );

    expect(merged['professionalTitle'], 'Carpenter');
    expect(merged['skills'], ['Cabinet making']);
    expect(merged['bilingualBio'], 'Experienced carpenter.');
  });

  test('birthday, sex and religion are filled only when written', () {
    final autofill = buildNsrpAutofill({
      'dateOfBirth': '1999-04-12',
      'sex': 'Female',
      'sexSourceQuote': 'Sex: Female',
      'religion': 'Roman Catholic',
      'placeOfBirth': 'Rodriguez, Rizal',
    }, source: 'resume_upload');
    expect(autofill['personal'], {
      'dateOfBirth': '1999-04-12',
      'sex': 'Female',
      'religion': 'Roman Catholic',
      'placeOfBirth': 'Rodriguez, Rizal',
    });
  });

  test('sex without an explicit Sex/Gender label on the resume is dropped', () {
    expect(resumeStatedSex({'sex': 'Female'}), '');
    expect(resumeStatedSex({'sex': 'Female', 'sexSourceQuote': 'Ms. Ana'}), '');
    expect(
      resumeStatedSex({'sex': 'Male', 'sexSourceQuote': 'Gender: Female'}),
      '',
    );
  });

  test('impossible or unlikely birth dates are not suggested', () {
    final today = DateTime(2026, 12, 8);
    expect(resumeBirthDate('2001-02-30', today: today), '');
    expect(resumeBirthDate('April 12, 1999', today: today), '');
    expect(resumeBirthDate('2020-01-01', today: today), '');
    expect(resumeBirthDate('1999-04-12', today: today), '1999-04-12');
  });

  test('name parts, height and civil status come only from the resume', () {
    final autofill = buildNsrpAutofill({
      'fullName': 'Juan S. Dela Cruz',
      'firstName': 'Juan',
      'middleName': 'Santos',
      'lastName': 'Dela Cruz',
      'height': '5\'4"',
      'civilStatus': 'single',
      'placeOfBirth': 'Rodriguez, Rizal',
    }, source: 'resume_upload');
    final fields = autofill['fields'] as Map<String, String>;
    expect(fields['firstName'], 'Juan');
    expect(fields['middleName'], 'Santos');
    expect(fields['lastName'], 'Dela Cruz');
    final personal = autofill['personal'] as Map<String, String>;
    expect(personal['height'], '5 ft 4 in');
    expect(personal['civilStatus'], 'Single');
    expect(personal['placeOfBirth'], 'Rodriguez, Rizal');
  });

  test('nothing is filled when the resume does not state it', () {
    final autofill = buildNsrpAutofill({
      'fullName': 'Account Name',
      'fullNameFromAccount': true,
      'skills': ['Cooking'],
    }, source: 'resume_upload');
    expect(autofill['fields'], isEmpty);
    final personal = autofill['personal'] as Map<String, String>;
    expect(personal.containsKey('height'), isFalse);
    expect(personal.containsKey('civilStatus'), isFalse);
  });

  test('height suggestions use the NSRP feet unit', () {
    expect(resumeHeight('160 cm'), '5 ft 3 in');
    expect(resumeHeight('1.58 m'), '5 ft 2 in');
    expect(resumeHeight('5 ft 7 in'), '5 ft 7 in');
    expect(resumeHeight('160'), '5 ft 3 in');
    expect(resumeHeight('tall'), '');
    expect(resumeHeight('15 cm'), '');
  });

  test('civil status suggestions are limited to the NSRP choices', () {
    expect(resumeCivilStatus('single'), 'Single');
    expect(resumeCivilStatus('Married'), 'Married');
    expect(resumeCivilStatus('Widower'), 'Widowed');
    expect(resumeCivilStatus('Divorced'), '');
    expect(resumeCivilStatus('Annulled'), '');
    expect(resumeCivilStatus('Legally separated'), '');
    expect(resumeCivilStatus('Live-in'), '');
    expect(resumeCivilStatus('Unmarried'), '');
    expect(resumeCivilStatus('Never married'), '');
    expect(resumeCivilStatus('N/A'), '');
  });
}
