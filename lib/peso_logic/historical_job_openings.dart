import 'dart:convert';

import 'package:flutter/services.dart';

import '../peso_models/job_posting.dart';

const String _historicalSnapshotAsset = 'mini_ai/data/source_jobs_v1.json';

List<Map<String, dynamic>>? _historicalSnapshot;

Future<List<Map<String, dynamic>>> loadHistoricalJobOpenings() async {
  final cached = _historicalSnapshot;
  if (cached != null) return cached;

  final jobs = parseHistoricalJobOpenings(
    await rootBundle.loadString(_historicalSnapshotAsset),
  );
  _historicalSnapshot = jobs;
  return jobs;
}

Future<List<Map<String, dynamic>>> jobListingsForDisplay({
  required List<Map<String, dynamic>> publishedJobs,
  required bool allowHistoricalFallback,
}) async {
  if (publishedJobs.isNotEmpty || !allowHistoricalFallback) {
    return publishedJobs;
  }
  return loadHistoricalJobOpenings();
}

List<Map<String, dynamic>> parseHistoricalJobOpenings(String json) {
  final decoded = jsonDecode(json);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Invalid historical PESO job snapshot');
  }
  final capturedAt = decoded['capturedAt'];
  final records = decoded['records'];
  if (capturedAt is! String || records is! List) {
    throw const FormatException('Historical PESO snapshot is incomplete');
  }

  final snapshotDate = capturedAt.split('T').first;
  return records
      .whereType<Map>()
      .map((record) => Map<String, dynamic>.from(record))
      .where(
        (job) =>
            job['status'] == 'active' &&
            job['category'] == PesoJobCategories.walkInApplication &&
            job['aiListingKind'] == 'role' &&
            job['isSynthetic'] != true &&
            (job['sourceUrl']?.toString().trim().isNotEmpty ?? false),
      )
      .map((job) {
        final description = job['description']?.toString() ?? '';
        return <String, dynamic>{
          ...job,
          'description': description
              .replaceFirst(
                RegExp(r'^\[PESO_PUBLIC_PDF_LISTING\|[^\]]*\]\s*'),
                '',
              )
              .trim(),
          'salary': '',
          'isPublicPdfListing': true,
          'isHistoricalListing': true,
          'sourceSnapshotCapturedAt': capturedAt,
          'availabilityNote':
              'Historical PESO source listing from the $snapshotDate snapshot. Current availability is not confirmed; contact PESO Montalban before travelling or applying.',
        };
      })
      .toList(growable: false);
}
