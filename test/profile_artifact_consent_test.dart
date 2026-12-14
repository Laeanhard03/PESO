import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/profile_artifact.dart';

void main() {
  test('profile worker consent toggles extraction without losing the file', () {
    final artifact = ProfileArtifactInput(
      fileName: 'resume.pdf',
      category: 'resume_upload',
      mimeType: 'application/pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
      storedArtifactId: 'artifact-7',
    );
    final declined = artifact.withoutProfileProcessingConsent();
    final allowedAgain = declined.withProfileProcessingConsent();

    expect(declined.includeInProfileWorker, isFalse);
    expect(allowedAgain.includeInProfileWorker, isTrue);
    expect(allowedAgain.bytes, artifact.bytes);
    expect(allowedAgain.storedArtifactId, 'artifact-7');
  });

  test('NSRP and resume artifacts can both be explicitly allowed', () {
    for (final category in ['resume_upload', 'nsrp_form']) {
      final artifact = ProfileArtifactInput(
        fileName: 'source.pdf',
        category: category,
        mimeType: 'application/pdf',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      expect(
        artifact.withoutProfileProcessingConsent().includeInProfileWorker,
        isFalse,
      );
      expect(
        artifact.withProfileProcessingConsent().includeInProfileWorker,
        isTrue,
      );
    }
  });
}
