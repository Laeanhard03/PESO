// TEMPORARY visual-QA helper. Sample applicants exist only in this script.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  const brgys = ['San Jose', 'Burgos', 'Balite', 'Manggahan', 'San Isidro', 'Geronimo'];
  final applicants = [
    for (var i = 0; i < 24; i++)
      Applicant(
        uid: 'u$i', id: i, name: 'Sample $i', barangay: brgys[i % brgys.length],
        targetJob: ['Office Staff', 'Machine Operator', 'Data Encoder'][i % 3],
        registeredDate: DateTime(2026, 11, 1).add(Duration(days: i)),
        yearsExperience: i % 5, resumeSubmitted: i % 4 != 0, formSubmitted: i % 3 != 0,
        matchStatus: ['pending', 'matched', 'not_matched'][i % 3],
        matchedJobsCount: i % 4, resumeFileName: 'resume.pdf',
      ),
  ];
  for (final size in {'mobile': const Size(390, 2600), 'desktop': const Size(1280, 2200)}.entries) {
    testWidgets('admin_analytics_${size.key}', (tester) async {
      tester.view.physicalSize = size.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
        debugShowCheckedModeBanner: false, theme: PesoTheme.light,
        home: Scaffold(backgroundColor: const Color(0xFFF8FAFB),
          body: Padding(padding: EdgeInsets.all(size.key == 'mobile' ? 14 : 24),
            child: ApplicantAnalyticsSection(applicants: applicants))),
      )));
      await base.shot(tester, key, 'admin_analytics_${size.key}');
    });
    testWidgets('admin_gate_${size.key}', (tester) async {
      tester.view.physicalSize = Size(size.value.width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
        debugShowCheckedModeBanner: false, theme: PesoTheme.light,
        home: const AdminDashboard())));
      await base.shot(tester, key, 'admin_gate_${size.key}');
    });
  }
}
