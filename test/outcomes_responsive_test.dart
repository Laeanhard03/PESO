import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_outcomes_tab.dart';

void main() {
  final outcomes = <Map<String, dynamic>>[
    <String, dynamic>{
      'status': 'passed',
      'job': 'Senior Application Support Specialist',
      'company': 'Montalban Technology Partners',
      'score': 96,
      'message': 'Your background meets the requirements for this role.',
    },
    <String, dynamic>{
      'status': 'action_plan',
      'job': 'Business Data Analyst',
      'company': 'Rizal Operations Group',
      'score': 52,
      'failed_skills': <String>[
        'Data visualization',
        'Advanced spreadsheet modeling',
        'Business intelligence reporting',
      ],
      'alt_jobs': <String>['Data Encoder', 'Operations Assistant'],
      'training': 'Data analytics fundamentals',
    },
    <String, dynamic>{
      'status': 'recommended',
      'job': 'Office Assistant',
      'company': 'Community Cooperative',
      'message': 'A career-planning recommendation.',
      'applicationSubmitted': true,
      'applicationStatus': 'under_review',
    },
  ];

  for (final size in <Size>[
    const Size(360, 800),
    const Size(768, 1024),
    const Size(1366, 900),
  ]) {
    testWidgets('outcome cards fit ${size.width.toInt()}px viewport', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UserOutcomesTab(
              assessmentOutcomes: outcomes,
              translate: (value) => value,
              primary: Colors.green,
              textDark: Colors.black87,
              textLight: Colors.black54,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Application Tracker'), findsNothing);
      expect(find.text('Career Outcomes & Action Plans'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('career-outcome-passed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('career-outcome-action-plan')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('career-outcome-recommended')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Application Tracker is hidden from Outcomes by default', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: const [],
            applications: const [
              {
                'id': 'app-pending',
                'jobTitle': 'Office Assistant',
                'status': 'pending',
              },
            ],
            translate: (value) => value,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Application Tracker'), findsNothing);
    expect(find.text('Office Assistant'), findsNothing);
    expect(find.byKey(const Key('direct-peso-chat')), findsNothing);
  });

  testWidgets('Career Readiness is the first Outcomes panel when saved', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: [
              {
                'status': 'readiness',
                'job': 'Helper/Installer',
                'company': 'CYA Logistics, Inc.',
                'location': 'Rodriguez, Rizal',
                'aiMatchingStatus': 'unavailable',
                'answers': <String, String>{
                  'experience': 'Just starting',
                  'skills': 'I would like to learn',
                },
                'nextSteps': <String>[
                  'Review your independent AI category comparison.',
                  'Prepare your resume and supporting documents.',
                ],
                'requirements': <String>['At least high school graduate'],
              },
            ],
            onSubmitReadiness: (_) {},
            translate: (value) => value,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.text('Career Readiness'), findsOneWidget);
    expect(find.text('Saved Assessment'), findsOneWidget);
    expect(find.text('Your Application Journey'), findsOneWidget);
    expect(
      find.text('View readiness details, checklist & 2 answers'),
      findsOneWidget,
    );
    expect(find.text('We could not check this job'), findsNothing);
    expect(
      find.text('Requirements to confirm with the employer'),
      findsNothing,
    );
    expect(find.text('Application Tracker'), findsNothing);

    await tester.tap(find.byKey(const Key('readiness-details-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('We could not check this job'), findsOneWidget);
    expect(
      find.text('Requirements to confirm with the employer'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('action plan Chat PESO opens a course-specific contact action', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? contactedAbout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: [outcomes[1]],
            showPesoChat: true,
            onContactPeso: (details) => contactedAbout = details,
            translate: (value) => value,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Identified Skill Gaps'), findsOneWidget);
    expect(find.text('Alternative Local Jobs'), findsOneWidget);
    expect(find.text('Data analytics fundamentals'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final contactButton = find.byKey(const Key('action-plan-peso-chat'));
    await tester.ensureVisible(contactButton);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.tap(contactButton);
    expect(tester.takeException(), isNull);
    expect(contactedAbout?['jobTitle'], 'Business Data Analyst');
    expect(contactedAbout?['training'], 'Data analytics fundamentals');
  });

  testWidgets('application tracker counts statuses and opens PESO contact', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final applications = <Map<String, dynamic>>[
      {
        'id': 'app-pending',
        'jobTitle': 'Office Assistant',
        'employer': 'Local Employer',
        'location': 'Rodriguez, Rizal',
        'status': 'pending',
        'submittedAt': '2026-12-04T01:40:00Z',
      },
      {
        'id': 'app-processing',
        'jobTitle': 'Safety Officer',
        'employer': 'Community Cooperative',
        'location': 'Rodriguez, Rizal',
        'status': 'under_review',
        'submittedAt': '2026-12-03T07:15:00Z',
      },
      {
        'id': 'app-submitted',
        'jobTitle': 'Data Encoder',
        'employer': 'PESO Montalban',
        'location': 'Rodriguez, Rizal',
        'status': 'accepted',
        'submittedAt': '2026-12-02T03:10:00Z',
      },
    ];
    var contactedApplication = <String, dynamic>{};
    var contactCallbackCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: const [],
            showApplicationTracker: true,
            applications: applications,
            showPesoChat: true,
            onContactPeso: (application) {
              contactCallbackCount++;
              contactedApplication =
                  application ?? <String, dynamic>{'direct': true};
            },
            translate: (value) => value,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.text('Application Tracker'), findsOneWidget);
    for (final status in ['saved', 'under-review', 'completed']) {
      final countCard = find.byKey(Key('tracker-count-$status'));
      expect(countCard, findsOneWidget);
      expect(
        find.descendant(of: countCard, matching: find.text('1')),
        findsOneWidget,
      );
    }
    expect(find.text('Office Assistant'), findsOneWidget);
    expect(find.text('PESO is processing this application.'), findsOneWidget);
    // Applying only saves the application; PESO receives it through the IT
    // Admin's report, so the tracker must never claim "Submitted to PESO".
    expect(find.text('Saved – waiting for PESO report'), findsOneWidget);
    expect(find.text('Under review'), findsWidgets);
    expect(find.text('Completed · Hired'), findsOneWidget);
    expect(find.textContaining('Submitted to PESO'), findsNothing);
    expect(tester.takeException(), isNull);

    final applicationChat = find.byKey(
      const Key('application-chat-app-pending'),
    );
    await tester.ensureVisible(applicationChat);
    await tester.pump(const Duration(milliseconds: 100));
    final scrollException = tester.takeException();
    expect(scrollException, isNull, reason: 'scroll to application chat');
    await tester.tap(applicationChat);
    expect(tester.takeException(), isNull, reason: 'tap application chat');
    expect(contactedApplication['id'], 'app-pending');

    final directChat = find.byKey(const Key('direct-peso-chat'));
    await tester.ensureVisible(directChat);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull, reason: 'scroll to direct chat');
    await tester.tap(directChat);
    expect(tester.takeException(), isNull, reason: 'tap direct chat');
    expect(contactCallbackCount, 2);
    expect(contactedApplication['direct'], isTrue);
  });

  testWidgets('Chat PESO is hidden by default and labels stay honest', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: [outcomes[1]],
            showApplicationTracker: true,
            applications: const [
              {
                'id': 'app-saved',
                'jobTitle': 'Data Encoder',
                'status': 'submitted',
                'submittedAt': '2026-12-02T03:10:00Z',
              },
            ],
            onContactPeso: (_) {},
            translate: (value) => value,
            primary: const Color(0xFF006D37),
            textDark: const Color(0xFF0F2A1E),
            textLight: const Color(0xFF4A5E54),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));

    expect(find.byKey(const Key('direct-peso-chat')), findsNothing);
    expect(find.byKey(const Key('direct-peso-concern-card')), findsNothing);
    expect(find.byKey(const Key('application-chat-app-saved')), findsNothing);
    expect(find.byKey(const Key('action-plan-peso-chat')), findsNothing);
    expect(find.text('Chat PESO'), findsNothing);
    expect(find.text('Saved – waiting for PESO report'), findsOneWidget);
    expect(find.textContaining('Submitted to PESO'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a request for more information stays in Under review', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserOutcomesTab(
            assessmentOutcomes: const [],
            showApplicationTracker: true,
            applications: const [
              {
                'id': 'app-needs-info',
                'jobTitle': 'Office Assistant',
                'employer': 'Local Employer',
                'location': 'Rodriguez, Rizal',
                'status': 'action_required',
                'submittedAt': '2026-12-04T01:40:00Z',
              },
            ],
            translate: (value) => value,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));

    final counts = {'saved': '0', 'under-review': '1', 'completed': '0'};
    for (final entry in counts.entries) {
      expect(
        find.descendant(
          of: find.byKey(Key('tracker-count-${entry.key}')),
          matching: find.text(entry.value),
        ),
        findsOneWidget,
        reason: entry.key,
      );
    }
    expect(find.text('Under review · Needs more information'), findsOneWidget);
    expect(find.text('Completed · Needs more information'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
