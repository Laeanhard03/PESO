import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/facebook_source_badge.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_vacancies_tab.dart';

void main() {
  final job = <String, dynamic>{
    'id': 'job-barista',
    'title': 'Barista / Store Crew',
    'company': 'Bean & Brew Cafe',
    'location': 'Rodriguez, Rizal',
    'salary': 'Salary not stated',
    'employmentType': 'Full-time',
    'vacancies': 4,
    'category': 'walk_in_application',
    'description': 'Qualifications:\n• Senior high school graduate',
    'requirements': ['Senior high school graduate'],
    'sourceType': 'facebook',
    'sourceUrl': 'https://www.facebook.com/PESOMontalban/posts/pfbid0abc',
  };

  testWidgets(
    'tapping a vacancy opens its full details in a pop-up, not the matched feed',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var evaluations = 0;
      // The same wiring the user dashboard uses for the Vacancies tab.
      final feed = UserJobFeedTab(
        userName: 'Test applicant',
        availableJobs: [job],
        selectedJob: job,
        onSelectJob: (_) {},
        onEvaluateJob: (_) => evaluations++,
        translate: (text) => text,
        primary: const Color(0xFF006D37),
        textDark: const Color(0xFF17352B),
        textLight: const Color(0xFF52675D),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: UserVacanciesTab(
                jobs: [job],
                onOpenJob: (opened) => feed.showJobDetails(context, opened),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      await tester.tap(find.text('Barista / Store Crew').first);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      final dialog = find.byType(Dialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Barista / Store Crew'),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('Senior high school graduate'),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(FacebookSourceBadge.label),
        ),
        findsOneWidget,
      );
      // Still on Vacancies, and nothing was sent to matching.
      expect(find.byType(UserVacanciesTab), findsOneWidget);
      expect(evaluations, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
