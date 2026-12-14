import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/peso_ai_engine.dart';
import 'package:peso_prototype/peso_models/profile_artifact.dart';

void main() {
  test('resume and NSRP files go to the hosted ChatGPT profile job', () async {
    List<String>? requestArtifactIds;
    var requestPersist = true;
    var requestRawText = '';

    final extracted = await PesoAIEngine.generateProfile(
      artifacts: [
        ProfileArtifactInput(
          fileName: 'resume.png',
          category: 'resume_upload',
          mimeType: 'image/png',
          bytes: Uint8List(0),
          storedArtifactId: 'saved-resume-9',
        ),
        ProfileArtifactInput(
          fileName: 'nsrp.pdf',
          category: 'nsrp_form',
          mimeType: 'application/pdf',
          bytes: Uint8List(0),
          storedArtifactId: 'saved-nsrp-2',
        ),
      ],
      rawText: 'Skills: Microsoft Excel',
      persist: false,
      createJob:
          ({required rawText, required artifactIds, required persist}) async {
            requestArtifactIds = artifactIds;
            requestPersist = persist;
            requestRawText = rawText;
            return {
              'job': {
                'jobId': 'chatgpt-job-1',
                'status': 'draft_ready',
                'profile': {
                  'education': ['BS Information Systems'],
                  'skills': ['Microsoft Excel'],
                },
                'sourceReading': {
                  'provider': 'chatgpt_mcp',
                  'status': 'complete',
                },
                'aiMatchingExtraction': {'status': 'verified'},
                'fieldEvidence': [
                  {'field': 'skills', 'verified': true},
                ],
                'saved': false,
              },
            };
          },
    );

    expect(requestArtifactIds, ['saved-resume-9', 'saved-nsrp-2']);
    expect(requestPersist, isFalse);
    expect(requestRawText, 'Skills: Microsoft Excel');
    expect(extracted['education'], ['BS Information Systems']);
    expect(extracted['_sourceReading']['provider'], 'chatgpt_mcp');
    expect(extracted['_aiMatchingExtraction']['status'], 'verified');
    expect(extracted['_fieldEvidence'], hasLength(1));
  });

  test('a declined document is not sent for hosted processing', () async {
    var dispatched = false;
    await expectLater(
      PesoAIEngine.generateProfile(
        artifacts: [
          ProfileArtifactInput(
            fileName: 'resume.pdf',
            category: 'resume_upload',
            mimeType: 'application/pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ).withoutProfileProcessingConsent(),
        ],
        createJob:
            ({required rawText, required artifactIds, required persist}) async {
              dispatched = true;
              return <String, dynamic>{};
            },
      ),
      throwsA(isA<StateError>()),
    );
    expect(dispatched, isFalse);
  });
}
