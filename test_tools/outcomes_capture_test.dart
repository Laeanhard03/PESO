// TEMPORARY visual-QA helper. Sample rows exist only in this render script.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/job_readiness_model.dart';
import 'package:peso_prototype/peso_ui/User/user_outcomes_tab.dart';
import 'screens_capture_test.dart' as base;

const _apps = [
  {'id': 'a', 'jobTitle': 'Field Account Officer', 'employer': 'Sample Bank', 'location': 'Rodriguez, Rizal', 'status': 'submitted', 'submittedAt': '2026-12-04T01:40:00Z'},
  {'id': 'b', 'jobTitle': 'Safety Officer', 'employer': 'Community Cooperative', 'location': 'Rodriguez, Rizal', 'status': 'under_review', 'submittedAt': '2026-12-03T07:15:00Z'},
  {'id': 'c', 'jobTitle': 'Food & Bakery Starter', 'employer': 'SEAP Montalban', 'location': 'Rodriguez, Rizal', 'status': 'accepted', 'submittedAt': '2026-11-26T06:10:00Z'},
  {'id': 'd', 'jobTitle': 'Data Encoder', 'employer': 'Local Office', 'location': 'Rodriguez, Rizal', 'status': 'action_required', 'submittedAt': '2026-11-20T06:10:00Z'},
];

void main() {
  setUpAll(base.loadFonts);
  final readiness = buildJobReadinessReport(const {
    'id': 'op', 'title': 'Machine Operator', 'company': 'Local Plant', 'location': 'Rodriguez, Rizal',
    'reqs': ['Driver license', 'Equipment safety experience'],
  }, const {'experience': 'Just starting', 'skills': 'I would like to learn', 'driverLicense': 'None yet', 'workLocation': 'I prefer nearby opportunities'});
  for (final size in {'mobile': const Size(390, 3600), 'desktop': const Size(1280, 3000)}.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final name = 'outcomes_${size.key}_${mode.name}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
          home: Scaffold(body: UserOutcomesTab(
            assessmentOutcomes: [
              {...readiness, 'status': 'readiness'},
              {'status': 'action_plan', 'job': 'Business Data Analyst', 'company': 'Sample Co.', 'failed_skills': ['SQL', 'Excel pivot tables'], 'alt_jobs': ['Data Encoder'], 'training': 'Data analytics fundamentals'},
            ],
            showApplicationTracker: true, applications: _apps,
            onContactPeso: (_) {}, translate: (v) => v,
            primary: const Color(0xFF006D37), textDark: const Color(0xFF0F2A1E), textLight: const Color(0xFF4A5E54),
          )),
        )));
        await base.shot(tester, key, name);
      });
    }
  }
}
