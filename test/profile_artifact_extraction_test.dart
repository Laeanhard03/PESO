import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:peso_prototype/peso_models/profile_artifact.dart';

void main() {
  test('a stored uploaded resume can be extracted without inline bytes', () {
    final artifact = ProfileArtifactInput(
      fileName: 'jobkonek-mock-resume.png',
      category: 'resume_upload',
      mimeType: 'image/png',
      bytes: Uint8List(0),
      storedArtifactId: 'saved-resume-9',
    );

    expect(artifact.canBeProcessedByProfileWorker, isTrue);
  });

  test('an empty inline resume without a stored ID cannot be extracted', () {
    final artifact = ProfileArtifactInput(
      fileName: 'resume.png',
      category: 'resume_upload',
      mimeType: 'image/png',
      bytes: Uint8List(0),
    );

    expect(artifact.canBeProcessedByProfileWorker, isFalse);
  });
}
