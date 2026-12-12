// TEMPORARY visual-QA helper. Sample rows exist only in this render script.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_vacancies_tab.dart';
import 'screens_capture_test.dart' as base;

final _jobs = [
  for (final r in [
    ['a', 'Office Staff / Admin Assistant', 'Montalban Trading Corp.', 92, 'walk_in_application'],
    ['b', 'Production Machine Operator', 'Rizal Manufacturing Inc.', 84, 'local_recruitment_activity'],
    ['c', 'Customer Service Representative', 'San Jose BPO Hub', 71, 'walk_in_application'],
    ['d', 'Delivery Driver (Class C)', 'Montalban Transport', 0, 'walk_in_application'],
  ])
    <String, dynamic>{
      'id': r[0], 'title': r[1], 'company': r[2], 'match': r[3], 'category': r[4],
      'location': 'Rodriguez, Rizal', 'type': 'Full-time', 'employmentType': 'Full-time',
      'vacancies': '3', 'description': 'Sample', 'reqs': <String>['Sample'],
      'image': '', 'status': 'active',
    },
];

Widget _wrap(GlobalKey key, ThemeMode mode, Widget body) => RepaintBoundary(
  key: key,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
    home: Scaffold(body: body),
  ),
);

void main() {
  setUpAll(base.loadFonts);
  for (final size in {'mobile': const Size(390, 2600), 'desktop': const Size(1280, 2200)}.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final tab in ['jobfeed', 'vacancies']) {
        final name = '${tab}_${size.key}_${mode.name}';
        testWidgets(name, (tester) async {
          tester.view.physicalSize = size.value;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final key = GlobalKey();
          await tester.pumpWidget(_wrap(key, mode, tab == 'jobfeed'
              ? UserJobFeedTab(
                  userName: 'Juan Dela Cruz', availableJobs: _jobs, selectedJob: null,
                  onSelectJob: (_) {}, onEvaluateJob: (_) {}, translate: (v) => v,
                  primary: const Color(0xFF006D37), textDark: Colors.black, textLight: Colors.grey)
              : UserVacanciesTab(jobs: _jobs, onOpenJob: (_) {})));
          await base.shot(tester, key, name);
        });
      }
    }
  }
}
