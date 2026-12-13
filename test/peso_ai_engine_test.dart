import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/peso_ai_engine.dart';
import 'package:peso_prototype/peso_models/profile_artifact.dart';

void main() {
  test(
    'stored resume references can be read without copying file bytes',
    () async {
      List<String>? requestArtifactIds;
      final extracted = await PesoAIEngine.generateProfile(
        artifacts: [
          ProfileArtifactInput(
            fileName: 'resume.png',
            category: 'resume_upload',
            mimeType: 'image/png',
            bytes: Uint8List(0),
            storedArtifactId: 'saved-resume-9',
          ),
        ],
        persist: false,
        localOnly: true,
        requestProfile:
            ({
              required rawText,
              required artifacts,
              required artifactIds,
              required persist,
              required localOnly,
            }) async {
              requestArtifactIds = artifactIds;
              return {
                'profile': {
                  'education': ['BS Information Systems'],
                },
              };
            },
      );

      expect(requestArtifactIds, ['saved-resume-9']);
      expect(extracted['education'], ['BS Information Systems']);
    },
  );

  test('profile extraction forwards local-only preview requests', () async {
    var requestLocalOnly = false;
    var requestPersist = true;
    List<String>? requestArtifactIds;
    List<Map<String, dynamic>>? requestArtifacts;
    final extracted = await PesoAIEngine.generateProfile(
      artifacts: [
        ProfileArtifactInput(
          fileName: 'resume.pdf',
          category: 'resume_upload',
          mimeType: 'application/pdf',
          bytes: Uint8List.fromList([1, 2, 3]),
          storedArtifactId: 'artifact-7',
        ),
      ],
      persist: false,
      localOnly: true,
      requestProfile:
          ({
            required rawText,
            required artifacts,
            required artifactIds,
            required persist,
            required localOnly,
          }) async {
            requestLocalOnly = localOnly;
            requestPersist = persist;
            requestArtifactIds = artifactIds;
            requestArtifacts = artifacts;
            return {
              'profile': {
                'skills': ['Welding'],
              },
              'sourceReading': {
                'resumePdfReading': {'status': 'complete'},
              },
            };
          },
    );

    expect(requestLocalOnly, isTrue);
    expect(requestPersist, isFalse);
    expect(requestArtifactIds, ['artifact-7']);
    expect(requestArtifacts, isEmpty);
    expect(extracted['skills'], ['Welding']);
    expect(extracted['_sourceReading'], {
      'resumePdfReading': {'status': 'complete'},
    });
  });
}
