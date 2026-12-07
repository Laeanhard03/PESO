import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/historical_job_openings.dart';
import 'package:peso_prototype/peso_models/job_posting.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('snapshot parser keeps only actual walk-in role listings', () {
    final snapshot = jsonEncode({
      'capturedAt': '2026-10-19T21:34:35.882Z',
      'records': [
        {
          'id': 'role-1',
          'status': 'active',
          'category': PesoJobCategories.walkInApplication,
          'aiListingKind': 'role',
          'isSynthetic': false,
          'sourceUrl': 'https://montalban.gov.ph/jobs.pdf',
          'description': '[PESO_PUBLIC_PDF_LISTING|title=Notice]\nActual role.',
          'salary': 'Not stated in source',
        },
        {
          'id': 'notice-1',
          'status': 'active',
          'category': PesoJobCategories.walkInApplication,
          'aiListingKind': 'notice',
          'sourceUrl': 'https://montalban.gov.ph/jobs.pdf',
        },
        {
          'id': 'synthetic-1',
          'status': 'active',
          'category': PesoJobCategories.walkInApplication,
          'aiListingKind': 'role',
          'isSynthetic': true,
          'sourceUrl': 'https://montalban.gov.ph/jobs.pdf',
        },
        {
          'id': 'inactive-1',
          'status': 'closed',
          'category': PesoJobCategories.walkInApplication,
          'aiListingKind': 'role',
          'sourceUrl': 'https://montalban.gov.ph/jobs.pdf',
        },
      ],
    });

    final jobs = parseHistoricalJobOpenings(snapshot);

    expect(jobs, hasLength(1));
    expect(jobs.single['id'], 'role-1');
    expect(jobs.single['isHistoricalListing'], isTrue);
    expect(jobs.single['isPublicPdfListing'], isTrue);
    expect(jobs.single['salary'], isEmpty);
    expect(jobs.single['description'], 'Actual role.');
    expect(
      jobs.single['availabilityNote'],
      contains('Current availability is not confirmed'),
    );
  });

  test(
    'saved jobs win, and historical fallback is limited to enabled empty feeds',
    () async {
      final savedJobs = <Map<String, dynamic>>[
        {'id': 'saved-job', 'title': 'Published opening'},
      ];

      expect(
        await jobListingsForDisplay(
          publishedJobs: savedJobs,
          allowHistoricalFallback: true,
        ),
        same(savedJobs),
      );
      expect(
        await jobListingsForDisplay(
          publishedJobs: const [],
          allowHistoricalFallback: false,
        ),
        isEmpty,
      );

      final historicalJobs = await jobListingsForDisplay(
        publishedJobs: const [],
        allowHistoricalFallback: true,
      );
      expect(historicalJobs, hasLength(greaterThan(200)));
      expect(
        historicalJobs.every((job) => job['isHistoricalListing'] == true),
        isTrue,
      );
      expect(historicalJobs.every((job) => job['salary'] == ''), isTrue);
      expect(
        historicalJobs.every(
          (job) =>
              job['category'] == PesoJobCategories.walkInApplication &&
              job['aiListingKind'] == 'role',
        ),
        isTrue,
      );
    },
  );
}
