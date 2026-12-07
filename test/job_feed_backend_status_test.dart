import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/job_posting.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_vacancies_tab.dart';

void main() {
  Widget screen({required bool loading, String? error, VoidCallback? retry}) =>
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: const [],
            jobsLoading: loading,
            jobLoadError: error,
            onRetryJobs: retry,
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (text) => text,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      );

  testWidgets('initial loading is not misrepresented as zero vacancies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(screen(loading: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Loading published PESO vacancies...'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-peso-jobs')), findsNothing);
  });

  testWidgets('API failures remain visible and allow retry', (tester) async {
    tester.view.physicalSize = const Size(1200, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;
    await tester.pumpWidget(
      screen(
        loading: false,
        error: 'Could not connect to the PESO job service.',
        retry: () => attempts++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('Could not connect to the PESO job service.'),
      findsOneWidget,
    );
    final control = find.byKey(const ValueKey('retry-peso-jobs'));
    expect(control, findsOneWidget);
    await tester.ensureVisible(control);
    await tester.tap(control);
    expect(attempts, 1);
  });

  testWidgets('historical source jobs warn and allow evaluation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final job = <String, dynamic>{
      'id': 'historical-role',
      'title': 'Historical role',
      'company': 'PESO source employer',
      'location': 'Rodriguez, Rizal',
      'type': 'Full-time',
      'vacancies': 'Not specified',
      'match': 73,
      'category': PesoJobCategories.walkInApplication,
      'status': 'active',
      'isHistoricalListing': true,
      'isPublicPdfListing': true,
      'availabilityNote': 'Current availability is not confirmed.',
      'sourceTitle': 'PESO source PDF',
      'sourcePageStart': 1,
      'sourcePageEnd': 1,
      'sourceUrl': 'https://dev.montalban.gov.ph/jobs.pdf',
      'reqs': <String>[],
      'description': 'Historical role.',
    };
    var evaluationCount = 0;
    var selectionCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: [job],
            selectedJob: job,
            onSelectJob: (_) => selectionCount++,
            onEvaluateJob: (_) => evaluationCount++,
            selectedLanguage: 'Tagalog',
            translate: (text) => text,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('historical-job-feed-notice')),
      findsOneWidget,
    );
    expect(find.text('73% match'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('job-feed-match-card-historical-role')),
    );
    await tester.pumpAndSettle();

    expect(selectionCount, 0);
    expect(
      find.text(
        'Historical PESO source listing — current availability not confirmed',
      ),
      findsOneWidget,
    );
    final evaluationButton = find.widgetWithText(
      FilledButton,
      'Evaluate Job Qualification',
    );
    expect(evaluationButton, findsOneWidget);
    expect(tester.widget<FilledButton>(evaluationButton).onPressed, isNotNull);
    await tester.ensureVisible(evaluationButton);
    await tester.tap(evaluationButton);
    await tester.pumpAndSettle();
    expect(evaluationCount, 1);
  });

  testWidgets('Job Vacancies shows nine shared cards and opens all Vacancies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jobs = List<Map<String, dynamic>>.generate(
      15,
      (index) => {
        'id': 'vacancy-${index + 1}',
        'title': 'Role ${index + 1}',
        'company': 'Employer ${index + 1}',
        'location': 'Rodriguez, Rizal',
        'category': PesoJobCategories.walkInApplication,
        'status': 'active',
        'type': 'Full-time',
        'vacancies': '1',
      },
    );
    var seeAllCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: jobs,
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            onSeeAllVacancies: () => seeAllCalls++,
            translate: (text) => text,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final section = find.byKey(const ValueKey('job-feed-vacancy-section'));
    await tester.ensureVisible(section);
    expect(
      find.descendant(of: section, matching: find.byType(UserVacancyCard)),
      findsNWidgets(9),
    );
    final seeAll = find.descendant(of: section, matching: find.text('See all'));
    await tester.tap(seeAll);
    expect(seeAllCalls, 1);
  });

  testWidgets('mobile Job Vacancies is one row with arrow navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jobs = List<Map<String, dynamic>>.generate(
      10,
      (index) => {
        'id': 'mobile-vacancy-${index + 1}',
        'title': 'Role ${index + 1}',
        'company': 'Employer ${index + 1}',
        'location': 'Rodriguez, Rizal',
        'category': PesoJobCategories.walkInApplication,
        'status': 'active',
        'suggestedForInterest': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: jobs,
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            onSeeAllVacancies: () {},
            translate: (text) => text,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final section = find.byKey(const ValueKey('job-feed-vacancy-section'));
    await tester.ensureVisible(section);
    final firstThree = [
      for (var index = 5; index <= 7; index++)
        find.byKey(ValueKey('job-feed-vacancy-card-mobile-vacancy-$index')),
    ];
    expect(
      find.descendant(of: section, matching: find.byType(UserVacancyCard)),
      findsNWidgets(3),
    );
    final positions = firstThree.map(tester.getTopLeft).toList();
    expect(positions[0].dy, positions[1].dy);
    expect(positions[1].dy, positions[2].dy);
    expect(positions[1].dx, greaterThan(positions[0].dx));
    expect(positions[2].dx, greaterThan(positions[1].dx));

    final nextArrow = find.descendant(
      of: section,
      matching: find.byTooltip('Next job vacancies'),
    );
    expect(nextArrow, findsOneWidget);
    await tester.tap(nextArrow);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('job-feed-vacancy-card-mobile-vacancy-8')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: section,
        matching: find.byTooltip('Previous job vacancies'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
