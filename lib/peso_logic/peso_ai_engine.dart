import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../peso_models/profile_artifact.dart';
import '../peso_services/peso_api_client.dart';

typedef ProfileExtractionRequest = Future<Map<String, dynamic>> Function({
  required String rawText,
  required List<Map<String, dynamic>> artifacts,
  required List<String> artifactIds,
  required bool persist,
  required bool localOnly,
});

/// Extracts supported profile facts through the authenticated server-side
/// PESO API's built-in PDF and image readers. Extraction stays server-side.
class PesoAIEngine {
  // Inline base64 bodies must stay below Vercel Functions' 4.5 MB request
  // limit. Normal onboarding uploads use owner-scoped GridFS IDs instead.
  static const int _maxInlineAttachmentBytes = 3 * 1024 * 1024;

  static Future<Map<String, dynamic>> generateProfile({
    required List<ProfileArtifactInput> artifacts,
    String? rawText,
    bool persist = true,
    required bool localOnly,
    @visibleForTesting ProfileExtractionRequest? requestProfile,
  }) async {
    final supplementalText = rawText?.trim() ?? '';
    final includedArtifacts = artifacts
        .where(
          (item) =>
              item.includeInProfileExtraction &&
              item.bytes.isNotEmpty &&
              _isSupportedMimeType(item.mimeType),
        )
        .toList();

    if (supplementalText.isEmpty && includedArtifacts.isEmpty) {
      throw StateError(
        'No resume file or resume/form text was received. Please retry onboarding.',
      );
    }

    final encodedArtifacts = <Map<String, dynamic>>[];
    final storedArtifactIds = <String>[];
    for (final artifact in includedArtifacts) {
      final storedId = artifact.storedArtifactId?.trim() ?? '';
      if (storedId.isNotEmpty) {
        storedArtifactIds.add(storedId);
        continue;
      }
      if (artifact.bytes.length > _maxInlineAttachmentBytes) {
        throw StateError(
          'Save this resume to your PESO documents before scanning it. Large files must use secure document storage.',
        );
      }
      encodedArtifacts.add(<String, dynamic>{
        'fileName': artifact.fileName,
        'category': artifact.category,
        'mimeType': artifact.mimeType.toLowerCase(),
        'base64': base64Encode(artifact.bytes),
      });
    }

    debugPrint(
      '[PESO Reader] Sending profile request to the authenticated PESO API (${encodedArtifacts.length} inline resume attachment(s), ${storedArtifactIds.length} stored resume reference(s)).',
    );
    final response = await (requestProfile ?? PesoApiClient.extractProfile)(
      rawText: supplementalText,
      artifacts: encodedArtifacts,
      artifactIds: storedArtifactIds,
      persist: persist,
      localOnly: localOnly,
    );
    final profile = response['profile'];
    if (profile is! Map) {
      throw StateError('The PESO API returned an invalid extracted profile.');
    }
    debugPrint('[PESO Reader] Secure profile extraction completed.');
    final result = Map<String, dynamic>.from(profile);
    final sourceReading = response['sourceReading'];
    if (sourceReading is Map) {
      result['_sourceReading'] = Map<String, dynamic>.from(sourceReading);
    }
    final matchingEvidence = response['aiMatchingExtraction'];
    if (matchingEvidence is Map) {
      result['_aiMatchingExtraction'] = Map<String, dynamic>.from(
        matchingEvidence,
      );
    }
    return result;
  }

  static bool _isSupportedMimeType(String value) => const {
    'application/pdf',
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/bmp',
    'image/gif',
  }.contains(value.toLowerCase());
}
