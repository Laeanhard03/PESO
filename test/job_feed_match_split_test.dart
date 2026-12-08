import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/job_posting.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';

Map<String, dynamic> _job(String id, String title, int? score) =>
    <String, dynamic>{
      'id': id,
      'title': title,
      'company': 'Employer $id',
      'location': 'Rodriguez, Rizal',
      'type': 'Full-time',
      'vacancies': '1',
      'match': 0,
      'category': PesoJobCategories.walkInApplication,
      'status': 'active',
      'reqs': <String>[],
      'description': '$title role.',
      'qualificationScore': ?score,
    };

void main() {
  test('preferred occupation first, then checked skills, then 50% and up', () {
    final preferred = {
      ..._job('p', 'Store Supervisor', 30),
      'inMatchFeed': true,
      'matchPreferredOccupations': ['Store Supervisor'],
    };
    final checked = {
      ..._job('c', 'Delivery Rider', 20),
      'inMatchFeed': true,
      'matchCheckedSkills': ['DRIVER'],
    };
    final high = {..._job('h', 'Office Clerk', 80), 'inMatchFeed': true};
    final low = {..._job('l', 'Rigger', 12), 'inMatchFeed': false};
    expect(jobIsInMatchFeed(preferred), isTrue);
    expect(jobIsInMatchFeed(low), isFalse);
    // Older rankings without the flag keep the 50% rule.
    expect(jobIsInMatchFeed(_job('o', 'Old', 60)), isTrue);
    final order = [high, checked, preferred]
      ..sort((a, b) => matchFeedGroup(a).compareTo(matchFeedGroup(b)));
    expect(order.map((job) => job['id']), ['p', 'c', 'h']);
  });

  testWidgets('jobs at 50% and up go to Match, the rest to Job Vacancies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jobs = [
      _job('a', 'Cashier', 42),
      _job('b', 'Data Encoder', 81),
      _job('c', 'Sales Clerk', 55),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: jobs,
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (text) => text,
            primary: const Color(0xFF236349),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Match — 2 jobs'), findsOneWidget);
    expect(find.text('81% match'), findsOneWidget);
    expect(find.text('55% match'), findsOneWidget);
    final vacancies = find.byKey(const ValueKey('job-feed-vacancy-section'));
    expect(vacancies, findsOneWidget);
    expect(
      find.descendant(of: vacancies, matching: find.textContaining('Cashier')),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: vacancies,
        matching: find.textContaining('Data Encoder'),
      ),
      findsNothing,
    );
    // Jobs that did not match still show how well they fit (1–100%).
    expect(
      find.descendant(of: vacancies, matching: find.text('42% fit')),
      findsOneWidget,
    );
  });
}
