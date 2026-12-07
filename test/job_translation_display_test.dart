import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';

void main() {
  testWidgets('job details show immediately while full content is prepared', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1060, 1450);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final role = <String, dynamic>{
      'id': 'job-details-fast-open',
      'title': 'Welder',
      'company': 'Public Employer',
      'location': 'Rodriguez, Rizal',
      'type': 'Full-time',
      'vacancies': '1',
      'description': 'Must have TESDA NC II.',
      'reqs': <String>['TESDA NC II'],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Demo User',
            availableJobs: [role],
            selectedJob: role,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (value) => value,
            primary: Colors.green,
            textDark: Colors.black,
            textLight: Colors.grey,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));

    final card = find.byKey(
      const ValueKey('job-feed-match-card-job-details-fast-open'),
    );
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pump();

    expect(find.byKey(const ValueKey('job-details-opening')), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Role Description'), findsOneWidget);
    expect(find.byKey(const ValueKey('job-details-opening')), findsNothing);
  });

  testWidgets(
    'selected role shows translated details and retains original requirements',
    (tester) async {
      tester.view.physicalSize = const Size(1060, 1450);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final role = <String, dynamic>{
        'id': '507f191e810c19729de860ea',
        'title': 'Welder',
        'company': 'Public Employer',
        'location': 'Rodriguez, Rizal',
        'salary': 'PHP 22,000',
        'type': 'Full-time',
        'vacancies': '1',
        'match': 0,
        'description': 'Must have TESDA NC II.',
        'reqs': <String>['TESDA NC II'],
        'image': '',
        'category': 'walk_in_application',
        'status': 'active',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UserJobFeedTab(
              userName: 'Demo User',
              availableJobs: [role],
              selectedJob: role,
              selectedLanguage: 'Tagalog',
              translatedJob: const {
                'title': 'Manghihinang',
                'description': 'Kailangan ang TESDA NC II.',
                'requirements': ['TESDA NC II'],
              },
              onSelectJob: (_) {},
              onEvaluateJob: (_) {},
              translate: (value) => value,
              primary: Colors.green,
              textDark: Colors.black,
              textLight: Colors.grey,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
      // Job details open in a dialog; it must show the latest translation.
      final card = find.byKey(
        const ValueKey('job-feed-match-card-507f191e810c19729de860ea'),
      );
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Manghihinang'), findsWidgets);
      expect(find.text('Kailangan ang TESDA NC II.'), findsWidgets);
      expect(
        find.text('Original English description & requirements'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an open job dialog shows a translation that arrives after opening',
    (tester) async {
      tester.view.physicalSize = const Size(1060, 1450);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final role = <String, dynamic>{
        'id': '507f191e810c19729de860eb',
        'title': 'Welder',
        'company': 'Public Employer',
        'location': 'Rodriguez, Rizal',
        'type': 'Full-time',
        'vacancies': '1',
        'match': 0,
        'description': 'Must have TESDA NC II.',
        'reqs': <String>['TESDA NC II'],
        'image': '',
        'category': 'walk_in_application',
        'status': 'active',
      };
      Map<String, dynamic>? selected;
      Map<String, dynamic>? translation;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return UserJobFeedTab(
                  userName: 'Demo User',
                  availableJobs: [role],
                  selectedJob: selected,
                  selectedLanguage: 'Tagalog',
                  translatedJob: translation,
                  translationLoading: selected != null && translation == null,
                  // Mirrors the dashboard: selecting a job updates state.
                  onSelectJob: (job) => setState(() => selected = job),
                  onEvaluateJob: (_) {},
                  translate: (value) => value,
                  primary: Colors.green,
                  textDark: Colors.black,
                  textLight: Colors.grey,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));

      final card = find.byKey(
        const ValueKey('job-feed-match-card-507f191e810c19729de860eb'),
      );
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Translating the selected listing...'), findsOneWidget);

      // The translation request finishes while the dialog is still open.
      rebuild(() {
        translation = const {
          'title': 'Manghihinang',
          'description': 'Kailangan ang TESDA NC II.',
          'requirements': ['TESDA NC II'],
        };
      });
      await tester.pumpAndSettle();
      expect(find.text('Kailangan ang TESDA NC II.'), findsOneWidget);
      expect(
        find.text('Original English description & requirements'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
