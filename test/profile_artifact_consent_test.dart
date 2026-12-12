import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/profile_artifact.dart';

void main() {
  test(
    'local processing consent toggles extraction without losing the file',
    () {
      final artifact = ProfileArtifactInput(
        fileName: 'resume.pdf',
        category: 'resume_upload',
        mimeType: 'application/pdf',
        bytes: Uint8List.fromList([1, 2, 3]),
        storedArtifactId: 'artifact-7',
      );
      final declined = artifact.withoutLocalProcessing();
      final allowedAgain = declined.withLocalProcessingConsent();

      expect(declined.includeInProfileExtraction, isFalse);
      expect(allowedAgain.includeInProfileExtraction, isTrue);
      expect(allowedAgain.bytes, artifact.bytes);
      expect(allowedAgain.storedArtifactId, 'artifact-7');
    },
  );
}
