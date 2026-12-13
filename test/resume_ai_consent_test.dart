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
                answer = await askResumeLocalProcessingConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answer;
  }

  testWidgets('local processing consent explains no Gemini is used', (
    tester,
  ) async {
    await openConsent(tester);
    expect(find.textContaining('RA 10173'), findsWidgets);
    expect(find.textContaining('height or civil status'), findsOneWidget);
    expect(
      find.textContaining('PESO JobKonek server processes your resume'),
      findsOneWidget,
    );
    expect(
      find.textContaining('built-in document text extraction and OCR'),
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
      find.textContaining(
        'not sent to Google Gemini or another third-party AI service',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('No, I will fill it in'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('resume-local-processing-consent-dialog')),
      findsNothing,
    );
  });

  testWidgets('agreeing allows local resume processing', (tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answer = await askResumeLocalProcessingConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resume-local-consent-allow')));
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
            onPressed: () => askResumeLocalProcessingConsent(
              context,
              profileWillBeSaved: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'saves extracted resume details to your profile for job recommendations',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'NSRP form suggestions are not submitted automatically',
      ),
      findsOneWidget,
    );
  });

  testWidgets('resume suggestions use local-only, non-persisting extraction', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ResumeAutofillResult? result;
    var calls = 0;
    var localOnlyRequest = false;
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
                localProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                      required localOnly,
                    }) async {
                      calls++;
                      localOnlyRequest = localOnly;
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
    await tester.tap(find.byKey(const Key('resume-local-consent-allow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(localOnlyRequest, isTrue);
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
    var requestLocalOnly = false;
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
                localProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                      required localOnly,
                    }) async {
                      calls++;
                      requestArtifactId =
                          artifacts.single.storedArtifactId as String;
                      requestLocalOnly = localOnly;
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
    await tester.tap(find.byKey(const Key('resume-local-consent-allow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(requestArtifactId, 'saved-resume-9');
    expect(requestLocalOnly, isTrue);
    expect(requestPersist, isFalse);
    expect(result?.autofill?['education'], [
      'Bachelor of Science in Information Systems',
    ]);
  });

  testWidgets('declining local processing does not call the resume reader', (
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
                localProfileReader:
                    ({
                      required artifacts,
                      required rawText,
                      required persist,
                      required localOnly,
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
