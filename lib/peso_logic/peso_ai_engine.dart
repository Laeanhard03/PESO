import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../peso_models/profile_artifact.dart';
import '../peso_services/peso_api_client.dart';
import '../peso_services/profile_artifact_service.dart';

typedef ProfileExtractionRequest = Future<Map<String, dynamic>> Function({
  required String rawText,
  required List<Map<String, dynamic>> artifacts,
  required List<String> artifactIds,
  required bool persist,
  required bool localOnly,
});

typedef ProfileJobCreateRequest = Future<Map<String, dynamic>> Function({
  required String rawText,
  required List<String> artifactIds,
  required bool persist,
});

typedef ProfileJobStatusRequest = Future<Map<String, dynamic>> Function(
  String jobId,
);

/// Runs profile extraction through the hosted ChatGPT worker and JobKonek MCP.
/// Documents stay in owner-scoped GridFS; Flutter submits IDs and polls status.
/// `localOnly` is retained for the built-in server reader, with no Gemini call.
class PesoAIEngine {
  static const int _maxInlineAttachmentBytes = 3 * 1024 * 1024;
  static const Duration _jobTimeout = Duration(minutes: 12);
  static const List<Duration> _pollDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 7),
    Duration(seconds: 9),
  ];

  static Future<Map<String, dynamic>> generateProfile({
    required List<ProfileArtifactInput> artifacts,
    String? rawText,
    bool persist = true,
    required bool localOnly,
    @visibleForTesting ProfileExtractionRequest? requestProfile,
    @visibleForTesting ProfileJobCreateRequest? createJob,
    @visibleForTesting ProfileJobStatusRequest? getJob,
  }) async {
    final supplementalText = rawText?.trim() ?? '';
    final supportedArtifacts = artifacts
        .where((item) => item.canBeProfileExtracted)
        .toList();
    final processingArtifacts = localOnly
        ? supportedArtifacts
            .where((item) => item.includeInProfileExtraction)
            .toList()
        : supportedArtifacts.where((item) => item.includeInAi).toList();

    if (supplementalText.isEmpty && processingArtifacts.isEmpty) {
      throw StateError(
        'No resume file or resume/form text was received. Please retry onboarding.',
      );
    }

    if (localOnly) {
      final encodedArtifacts = <Map<String, dynamic>>[];
      final storedArtifactIds = <String>[];
      for (final artifact in processingArtifacts) {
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
        '[PESO Reader] Sending profile request to the authenticated local reader (${encodedArtifacts.length} inline attachment(s), ${storedArtifactIds.length} stored reference(s)).',
      );
      final response = await (requestProfile ?? PesoApiClient.extractProfile)(
        rawText: supplementalText,
        artifacts: encodedArtifacts,
        artifactIds: storedArtifactIds,
        persist: persist,
        localOnly: true,
      );
      final profile = response['profile'];
      if (profile is! Map) {
        throw StateError('The PESO API returned an invalid extracted profile.');
      }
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

    final documentIds = <String>[];
    for (final artifact in processingArtifacts) {
      var storedId = artifact.storedArtifactId?.trim() ?? '';
      if (storedId.isEmpty) {
        final saved = await ProfileArtifactService.saveArtifacts(
          <ProfileArtifactInput>[artifact],
        );
        if (saved.warnings.isNotEmpty || saved.records.length != 1) {
          throw StateError(
            saved.warnings.isEmpty
                ? 'The document could not be saved for secure AI processing.'
                : saved.warnings.first,
          );
        }
        storedId = (saved.records.single['id'] ??
                saved.records.single['storagePath'])
            ?.toString()
            .trim() ??
            '';
      }
      if (storedId.isEmpty) {
        throw StateError(
          'The uploaded document has no secure JobKonek storage reference.',
        );
      }
      documentIds.add(storedId);
    }

    debugPrint(
      '[PESO AI] Queuing hosted ChatGPT profile scan (${documentIds.length} stored document(s)).',
    );
    final created = await (createJob ?? PesoApiClient.createProfileJob)(
      rawText: supplementalText,
      artifactIds: documentIds,
      persist: persist,
    );
    var job = created['job'] is Map
        ? Map<String, dynamic>.from(created['job'] as Map)
        : <String, dynamic>{};
    final jobId = job['jobId']?.toString() ?? '';
    if (jobId.isEmpty) {
      throw StateError('JobKonek did not return a profile-processing job ID.');
    }

    const actionableWorkerErrors = <String>{
      'worker_not_configured',
      'worker_auth_failed',
      'chatgpt_login_required',
      'chatgpt_thinking_not_enabled',
      'chatgpt_provider_not_ready',
    };
    final initialError = job['error']?.toString() ?? '';
    if (actionableWorkerErrors.contains(initialError)) {
      throw StateError(
        'The hosted ChatGPT worker needs setup or sign-in ($initialError). Your documents remain safely stored; an administrator can reconnect the worker and you can retry.',
      );
    }

    final stopwatch = Stopwatch()..start();
    var pollIndex = 0;
    while (stopwatch.elapsed < _jobTimeout) {
      if (job['status'] == 'draft_ready') {
        final rawProfile = job['profile'];
        if (rawProfile is! Map) {
          throw StateError('ChatGPT returned an invalid profile extraction.');
        }
        final result = Map<String, dynamic>.from(rawProfile);
        final sourceReading = job['sourceReading'];
        result['_sourceReading'] = sourceReading is Map
            ? Map<String, dynamic>.from(sourceReading)
            : <String, dynamic>{
                'provider': 'chatgpt_mcp',
                'status': 'complete',
                'documentCount': documentIds.length,
              };
        final matchingEvidence = job['aiMatchingExtraction'];
        if (matchingEvidence is Map) {
          result['_aiMatchingExtraction'] =
              Map<String, dynamic>.from(matchingEvidence);
        }
        if (job['fieldEvidence'] is List) {
          result['_fieldEvidence'] =
              List<dynamic>.from(job['fieldEvidence'] as List);
        }
        if (job['conflicts'] is List) {
          result['_conflicts'] = List<dynamic>.from(job['conflicts'] as List);
        }
        result['_saved'] = job['saved'] == true;
        result['_jobMatching'] = job['jobMatching'];
        debugPrint('[PESO AI] Hosted ChatGPT profile scan completed.');
        return result;
      }

      if (job['status'] == 'failed') {
        final failureCode = job['error']?.toString() ?? 'profile_extraction_failed';
        throw StateError(
          'ChatGPT profile extraction failed ($failureCode). Your original documents remain available.',
        );
      }

      final errorCode = job['error']?.toString() ?? '';
      if (actionableWorkerErrors.contains(errorCode)) {
        throw StateError(
          'The hosted ChatGPT worker needs configuration or reauthorization. Your documents remain safely stored.',
        );
      }

      await Future<void>.delayed(
        _pollDelays[pollIndex < _pollDelays.length ? pollIndex : _pollDelays.length - 1],
      );
      if (pollIndex < _pollDelays.length - 1) pollIndex++;
      final status = await (getJob ?? PesoApiClient.getProfileJob)(jobId);
      final updatedJob = status['job'];
      if (updatedJob is! Map) {
        throw StateError('JobKonek returned an invalid profile-job status.');
      }
      job = Map<String, dynamic>.from(updatedJob);
    }

    throw StateError(
      'Profile extraction is still processing. Your documents and job are saved; reopen the profile scan or retry to retrieve the result.',
    );
  }
}
