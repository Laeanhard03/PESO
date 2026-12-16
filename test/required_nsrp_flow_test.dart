import 'package:flutter_test/flutter_test.dart';

import '../lib/peso_logic/required_nsrp_flow.dart';

void main() {
  test('reads the saved resume before opening the missing NSRP form', () async {
    var readCalls = 0;
    Map<String, dynamic>? receivedAutofill;

    await openRequiredNsrpForm(
      resumeAlreadySaved: true,
      readSavedResume: () async {
        readCalls++;
        return (canProceed: true, autofill: {'education': ['Bachelor of Science in Information Systems']});
      },
      editForm: ({aiAutofill}) async {
        receivedAutofill = aiAutofill;
      },
    );

    expect(readCalls, 1);
    expect(receivedAutofill?['education'], [
      'Bachelor of Science in Information Systems',
    ]);
  });

  test('opens the NSRP form without reading when no resume is saved', () async {
    var readCalls = 0;
    Map<String, dynamic>? receivedAutofill = {'unexpected': true};

    await openRequiredNsrpForm(
      resumeAlreadySaved: false,
      readSavedResume: () async {
        readCalls++;
        return (canProceed: true, autofill: {'education': ['Should not be read']});
      },
      editForm: ({aiAutofill}) async {
        receivedAutofill = aiAutofill;
      },
    );

    expect(readCalls, 0);
    expect(receivedAutofill, isNull);
  });

  test('failed extraction does not open NSRP without explicit manual choice', () async {
    var opened = false;
    await openRequiredNsrpForm(resumeAlreadySaved: true,
      readSavedResume: () async => (canProceed: false, autofill: null),
      editForm: ({aiAutofill}) async { opened = true; });
    expect(opened, isFalse);
  });

}
