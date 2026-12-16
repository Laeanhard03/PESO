import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/profile_artifact.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/resume_ai_autofill.dart';

void main() {
  Future<bool?> openConsent(WidgetTester tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answer = await askResumeProcessingConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answer;
  }

  testWidgets('hosted processing consent explains ChatGPT page reading', (
    tester,
  ) async {
    await openConsent(tester);
    expect(find.textContaining('RA 10173'), findsWidgets);
    expect(find.textContaining('For this preview'), findsOneWidget);
    expect(find.textContaining('when either is replaced'), findsOneWidget);
    expect(find.textContaining('height or civil status'), findsOneWidget);
    expect(
      find.textContaining('page images are shown to ChatGPT'),
      findsOneWidget,
    );
    expect(
      find.textContaining('full page image for processing'),
      findsOneWidget,
    );
    expect(
      find.textContaining('resume document may already be stored'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'suggestions are not saved to your NSRP form or profile',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('not to return government ID numbers'),
      findsOneWidget,
    );
    await tester.tap(find.text('No, I will fill it in'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('resume-processing-consent-dialog')),
      findsNothing,
    );
  });

  testWidgets('agreeing allows hosted resume processing', (tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answer = await askResumeProcessingConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resume-processing-consent-allow')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('persistent profile retry explains what is saved', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                askResumeProcessingConsent(context, profileWillBeSaved: true),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('For this preview'), findsNothing);
    expect(find.textContaining('when either is replaced'), findsOneWidget);
    expect(
      find.textContaining(
        'saves extracted resume details to your profile for job recommendations',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'NSRP form suggestions are separate and are not submitted automatically',
      ),
      findsOneWidget,
    );
  });

  testWidgets('resume suggestions use hosted, non-persisting extraction', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ResumeAutofillResult? result;
    var calls = 0;
    var persistRequest = true;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await readResumeForNsrpAutofill(
                context,
                artifacts: [
                  ProfileArtifactInput(
                    fileName: 'resume.pdf',
                    category: 'resume_upload',
                    mimeType: 'application/pdf',
                    bytes: Uint8List.fromList([1, 2, 3]),
                  ),
                ],
                source: 'resume_upload',
                hostedProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                    }) async {
                      calls++;
                      persistRequest = persist;
                      return {
                        'skills': ['Welding'],
                      };
                    },
              );
            },
            child: const Text('read'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('read'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resume-processing-consent-allow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(persistRequest, isFalse);
    expect(result?.consented, isTrue);
    expect(result?.autofill?['skills'], ['Welding']);
  });

  testWidgets('saved uploaded resume can provide NSRP suggestions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ResumeAutofillResult? result;
    var calls = 0;
    var requestArtifactId = '';
    var requestPersist = true;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await readSavedResumeForNsrpAutofill(
                context,
                savedArtifacts: [
                  {
                    'id': 'saved-resume-9',
                    'category': 'resume_upload',
                    'fileName': 'jobkonek-mock-resume.png',
                    'mimeType': 'image/png',
                  },
                ],
                hostedProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                    }) async {
                      calls++;
                      requestArtifactId =
                          artifacts.single.storedArtifactId as String;
                      requestPersist = persist;
                      return {
                        'education': [
                          'Bachelor of Science in Information Systems',
                        ],
                        'skills': ['Excel', 'SQL'],
                      };
                    },
              );
            },
            child: const Text('read saved resume'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('read saved resume'));
    await tester.pumpAndSettle();
    expect(calls, 0, reason: 'reading must wait for the applicant consent');
    await tester.tap(find.byKey(const Key('resume-processing-consent-allow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(requestArtifactId, 'saved-resume-9');
    expect(requestPersist, isFalse);
    expect(result?.autofill?['education'], [
      'Bachelor of Science in Information Systems',
    ]);
  });

  testWidgets('declining hosted processing does not call the profile worker', (
    tester,
  ) async {
    ResumeAutofillResult? result;
    var calls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await readResumeForNsrpAutofill(
                context,
                artifacts: [
                  ProfileArtifactInput(
                    fileName: 'resume.pdf',
                    category: 'resume_upload',
                    mimeType: 'application/pdf',
                    bytes: Uint8List.fromList([1, 2, 3]),
                  ),
                ],
                source: 'resume_upload',
                hostedProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                    }) async {
                      calls++;
                      return {
                        'skills': ['Welding'],
                      };
                    },
              );
            },
            child: const Text('read'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('read'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No, I will fill it in'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(result?.consented, isFalse);
    expect(result?.autofill, isNull);
  });
}
