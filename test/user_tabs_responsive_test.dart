import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/job_posting.dart';
import 'package:peso_prototype/peso_ui/User/user_ui.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_ai_profile_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_outcomes_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_settings_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_account_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_vacancies_tab.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';

void main() {
  testWidgets('mobile Job Feed shows three match cards across', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final jobs = <Map<String, dynamic>>[
      for (var index = 1; index <= 3; index++)
        {
          'id': 'match-$index',
          'title': 'Match job $index',
          'company': 'Employer $index',
          'location': 'Rodriguez, Rizal',
          'type': 'Full-time',
          'vacancies': 7,
          'salary': 'PHP 14,800 / month',
          'category': PesoJobCategories.walkInApplication,
          'description': 'Help customers and support daily store operations.',
          'reqs': <String>['Customer service skills'],
          'match': index == 1
              ? 84
              : index == 2
              ? 81
              : 79,
          'suggestedForInterest': true,
        },
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Applicant',
            availableJobs: jobs,
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (text) => text,
            primary: const Color(0xFF176B49),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('job-feed-profile-avatar')), findsOneWidget);
    expect(
      find.byKey(const Key('job-feed-profile-online-dot')),
      findsOneWidget,
    );
    final cards = [
      for (var index = 1; index <= 3; index++)
        find.byKey(ValueKey('job-feed-match-card-match-$index')),
    ];
    final positions = cards.map(tester.getTopLeft).toList();
    expect(positions[0].dy, positions[1].dy);
    expect(positions[1].dy, positions[2].dy);
    expect(positions[1].dx, greaterThan(positions[0].dx));
    expect(positions[2].dx, greaterThan(positions[1].dx));
    expect(
      positions[2].dx + tester.getSize(cards[2]).width,
      lessThanOrEqualTo(tester.view.physicalSize.width),
    );
    expect(find.text('+84%'), findsOneWidget);
    expect(find.text('Job Vacancies'), findsOneWidget);
    final firstVacancy = find.byKey(
      const ValueKey('job-feed-vacancy-card-match-1'),
    );
    final secondVacancy = find.byKey(
      const ValueKey('job-feed-vacancy-card-match-2'),
    );
    final thirdVacancy = find.byKey(
      const ValueKey('job-feed-vacancy-card-match-3'),
    );
    expect(
      tester.getTopLeft(firstVacancy).dy,
      tester.getTopLeft(secondVacancy).dy,
    );
    expect(
      tester.getTopLeft(secondVacancy).dx,
      greaterThan(tester.getTopLeft(firstVacancy).dx),
    );
    expect(
      tester.getTopLeft(thirdVacancy).dy,
      greaterThan(tester.getTopLeft(firstVacancy).dy),
    );
    expect(
      tester.getTopLeft(thirdVacancy).dx,
      closeTo(tester.getTopLeft(firstVacancy).dx, 1),
    );
    expect(
      tester.getTopLeft(thirdVacancy).dx + tester.getSize(thirdVacancy).width,
      lessThanOrEqualTo(tester.view.physicalSize.width),
    );

    await tester.ensureVisible(cards.first);
    await tester.tap(cards.first);
    await tester.pumpAndSettle();
    final lastDetail = find.text('No automatic expiration');
    expect(lastDetail, findsOneWidget);
    expect(
      tester.getBottomRight(lastDetail).dy,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    expect(find.text('Role Description'), findsOneWidget);
    expect(find.text('AI Extracted Requirements'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Job Feed cards and events stay readable in dark mode', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: PesoTheme.light,
        darkTheme: PesoTheme.dark,
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Applicant',
            availableJobs: const [
              {
                'id': 'dark-mode-job',
                'title': 'Customer Assistant',
                'company': 'Local Employer',
                'location': 'Rodriguez, Rizal',
                'type': 'Full-time',
                'category': PesoJobCategories.walkInApplication,
                'description': 'Support customers.',
                'reqs': <String>['Customer service'],
              },
            ],
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (text) => text,
            primary: const Color(0xFF176B49),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    final vacancySection = tester.widget<Container>(
      find.byKey(const ValueKey('job-feed-vacancy-section')),
    );
    expect(
      (vacancySection.decoration! as BoxDecoration).color,
      PesoTheme.darkSurface,
    );
    final eventsCalendar = tester.widget<Container>(
      find.byKey(const Key('peso-events-calendar-container')),
    );
    expect(
      (eventsCalendar.decoration! as BoxDecoration).color,
      PesoTheme.darkSurface,
    );
    final vacancyCard = find.byKey(
      const ValueKey('job-feed-vacancy-card-dark-mode-job'),
    );
    await tester.ensureVisible(vacancyCard);
    await tester.tap(vacancyCard);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('Role Description')).style!.color,
      PesoTheme.darkText,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile user navigation shows the five destinations and opens Vacancies',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: UserProfile()));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Guide me'), findsOneWidget);
      for (final label in [
        'Job Feed',
        'AI Profile',
        'Vacancies',
        'Outcomes',
        'Settings',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(const Key('jobseeker-mobile-navigation')),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('jobseeker-mobile-navigation')),
          matching: find.text('Vacancies'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(UserVacanciesTab), findsOneWidget);
      expect(find.text('Current openings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop user navigation shows and opens Vacancies', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: UserProfile()));
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.takeException(), isNull);
    final navigation = find.byKey(const Key('jobseeker-desktop-navigation'));
    expect(navigation, findsOneWidget);
    final vacanciesTab = find.descendant(
      of: navigation,
      matching: find.text('Vacancies'),
    );
    expect(vacanciesTab, findsOneWidget);

    await tester.tap(vacanciesTab);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(UserVacanciesTab), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Vacancies search filters published jobs and opens a listing', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? openedJobId;
    final jobs = <Map<String, dynamic>>[
      {
        'id': 'driver-job',
        'title': 'Driver',
        'company': 'Montalban Transport',
        'location': 'San Jose',
        'employmentType': 'Full-time',
        'category': PesoJobCategories.walkInApplication,
        'status': 'active',
      },
      {
        'id': 'welder-job',
        'title': 'Welder',
        'company': 'Rizal Manufacturing',
        'location': 'Montalban',
        'employmentType': 'Full-time',
        'category': PesoJobCategories.seap,
        'status': 'active',
      },
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserVacanciesTab(
            jobs: jobs,
            onOpenJob: (job) => openedJobId = job['id']?.toString(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Driver'), findsOneWidget);
    expect(find.text('Welder'), findsOneWidget);

    final driverCard = find.byKey(const ValueKey('user-vacancy-driver-job'));
    final welderCard = find.byKey(const ValueKey('user-vacancy-welder-job'));
    expect(tester.getTopLeft(driverCard).dy, tester.getTopLeft(welderCard).dy);
    expect(
      tester.getTopLeft(welderCard).dx,
      greaterThan(tester.getTopLeft(driverCard).dx),
    );
    expect(tester.getSize(driverCard).width, greaterThan(130));
    expect(tester.getSize(driverCard).width, tester.getSize(welderCard).width);

    await tester.enterText(
      find.byKey(const Key('user-vacancies-search')),
      'welder',
    );
    await tester.pumpAndSettle();
    expect(find.text('Welder'), findsOneWidget);
    expect(find.text('Driver'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('user-vacancy-welder-job')));
    expect(openedJobId, 'welder-job');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Outcomes surfaces and readiness details follow dark mode', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final themeMode = ValueNotifier(ThemeMode.light);
    addTearDown(themeMode.dispose);

    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (context, mode, _) => MaterialApp(
          theme: PesoTheme.light,
          darkTheme: PesoTheme.dark,
          themeMode: mode,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: false),
              child: Scaffold(
                body: UserOutcomesTab(
                  assessmentOutcomes: [
                    {
                      'status': 'readiness',
                      'job': 'Store Associate',
                      'company': 'Montalban Market',
                      'aiMatchingStatus': 'unavailable',
                      'answers': {'experience': '1 year'},
                      'nextSteps': ['Prepare an updated resume.'],
                      'requirements': ['Confirm the shift schedule.'],
                      'strengths': ['Customer service'],
                      'improvements': ['Inventory systems'],
                      'message': 'Review your next steps with PESO.',
                    },
                    {
                      'status': 'passed',
                      'job': 'Office Assistant',
                      'company': 'Local Employer',
                      'score': 86,
                      'message': 'Your saved experience is relevant.',
                    },
                    {
                      'status': 'action',
                      'job': 'Warehouse Associate',
                      'company': 'Rizal Logistics',
                      'failed_skills': ['Forklift certification'],
                      'alt_jobs': ['Stock Clerk'],
                      'training': 'Basic warehouse safety',
                    },
                    {
                      'status': 'recommended',
                      'job': 'Service Crew',
                      'company': 'Community Foods',
                      'answers': {'experience': '1 year'},
                      'message': 'Explore this role with PESO.',
                    },
                  ],
                  applications: const [
                    {
                      'id': 'dark-app-1',
                      'jobTitle': 'Store Associate',
                      'employer': 'Montalban Market',
                      'status': 'under_review',
                      'submittedAt': '2026-12-04T10:00:00Z',
                    },
                  ],
                  showApplicationTracker: true,
                  translate: (text) => text,
                  primary: const Color(0xFF236349),
                  textDark: const Color(0xFF17352B),
                  textLight: const Color(0xFF52675D),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final readinessCard = find.byKey(const Key('readiness-report-card'));
    final readinessSurface = find
        .descendant(of: readinessCard, matching: find.byType(Container))
        .first;
    expect(
      tester.widget<AnimatedContainer>(readinessCard).duration,
      const Duration(milliseconds: 280),
    );
    expect(
      (tester.widget<Container>(readinessSurface).decoration! as BoxDecoration)
          .color,
      Colors.white,
    );
    themeMode.value = ThemeMode.dark;
    await tester.pumpAndSettle();

    for (final key in [
      const Key('readiness-report-card'),
      const ValueKey('career-outcome-passed'),
      const ValueKey('career-outcome-action-plan'),
      const ValueKey('career-outcome-recommended'),
      const ValueKey('tracker-application-dark-app-1'),
    ]) {
      expect(find.byKey(key), findsOneWidget);
      final card = tester.widget<AnimatedContainer>(find.byKey(key));
      expect(card.duration, const Duration(milliseconds: 280));
      final surface = find
          .descendant(of: find.byKey(key), matching: find.byType(Container))
          .first;
      expect(
        (tester.widget<Container>(surface).decoration! as BoxDecoration).color,
        PesoTheme.darkSurface,
      );
    }

    expect(
      tester.widget<Text>(find.text('Career Readiness')).style!.color,
      PesoTheme.darkText,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact dashboard menu opens all non-home screens without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: UserProfile()));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);

      final destinations = <Map<String, Object>>[
        {'label': 'Outcomes', 'value': 2, 'type': UserOutcomesTab},
        {'label': 'AI Profile', 'value': 1, 'type': UserAccountTab},
        {'label': 'Settings', 'value': 3, 'type': UserSettingsTab},
        {'label': 'My Account', 'value': 4, 'type': UserAccountTab},
      ];

      for (final destination in destinations) {
        final label = destination['label'];
        await tester.tap(find.byTooltip('Open dashboard navigation'));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 350));
        final menuEntry = find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<int> &&
              widget.value == destination['value'],
        );
        expect(
          menuEntry,
          findsOneWidget,
          reason: 'menu entry $label should be visible',
        );

        await tester.tap(menuEntry);
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byType(destination['type'] as Type),
          findsOneWidget,
          reason: 'navigation should open $label',
        );
        final screenException = tester.takeException();
        if (screenException != null) {
          debugPrint('CAPTURED_SCREEN_EXCEPTION ($label): $screenException');
        }
        expect(screenException, isNull, reason: 'screen $label');
      }
    },
  );

  testWidgets(
    'AI Profile opens dashboard and keeps extracted details available',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: UserProfile()));
      await tester.pump(const Duration(milliseconds: 600));

      await tester.tap(find.byTooltip('Open dashboard navigation'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is PopupMenuItem<int> && widget.value == 1,
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(UserAccountTab), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-section-activity')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));

      final extractedProfileButton = find.text('AI extraction & verification');
      await tester.ensureVisible(extractedProfileButton);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(extractedProfileButton);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(UserAiProfileTab), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
