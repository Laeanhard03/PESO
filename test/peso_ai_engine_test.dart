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
      processingConsent: true,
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
        processingConsent: true,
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

  test('reject short HEIC or HEIF headers without reading out of bounds', () {
    final header = Uint8List.fromList([0, 0, 0, 16, ...'ftypheic'.codeUnits, 0, 0, 0, 0]);
    for (var length = 0; length < 16; length++) {
      expect(profileFileMime('scan.heic', header.sublist(0, length)), isNull);
    }
    expect(profileFileMime('scan.HEIC', header), 'image/heic');
    expect(profileFileMime('scan.heif', Uint8List(16)), isNull);
  });

  test('replacement keeps the other latest document and deduplicates IDs', () {
    final saved = [
      for (final category in ['resume_upload', 'nsrp_form'])
        for (final version in [1, 3, 2])
          {'id': '$category-$version', 'category': category, 'uploadedAt': version},
    ];
    ProfileArtifactInput replacement(String kind) => ProfileArtifactInput(
      fileName: 'replacement.pdf', category: kind, mimeType: 'application/pdf',
      bytes: Uint8List(0), storedArtifactId: 'new',
    );
    for (final kind in ['resume_upload', 'nsrp_form']) {
      final result = latestProfileDocuments(saved: saved,
        fallback: [replacement(kind)], replacement: replacement(kind));
      expect(result.map((e) => e.storedArtifactId), kind == 'resume_upload'
        ? ['new', 'nsrp_form-3'] : ['resume_upload-3', 'new']);
    }
  });

  test('raw text also requires explicit consent', () async {
    var dispatched = false;
    await expectLater(PesoAIEngine.generateProfile(
      artifacts: const [], rawText: 'Synthetic evidence',
      createJob: ({required rawText, required artifactIds, required persist}) async {
        dispatched = true;
        return <String, dynamic>{};
      },
    ), throwsStateError);
    expect(dispatched, isFalse);
  });

  test('a review draft without a persisted result is not a saved profile', () async {
    await expectLater(PesoAIEngine.generateProfile(
      processingConsent: true, artifacts: const [], rawText: 'Synthetic evidence',
      createJob: ({required rawText, required artifactIds, required persist}) async =>
        {'job': {'jobId': 'test', 'status': 'draft_ready', 'saved': false, 'profile': {}}},
    ), throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not saved'))));
  });
}
