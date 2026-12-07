// TEMPORARY visual-QA helper: admin sections with no backend (empty/error states).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_pdf_link_ingestion.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_user_management_section.dart';
import 'package:peso_prototype/peso_ui/Admin/job_management_section.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  final sections = <String, Widget>{
    'jobs': const JobManagementSection(),
    'users': const AdminUserManagementSection(),
    'pdf': const AdminPdfLinkIngestionSection(),
  };
  for (final size in {'phone': const Size(390, 1700), 'desktop': const Size(1280, 1500)}.entries) {
    for (final entry in sections.entries) {
      testWidgets('admin_${entry.key}_${size.key}', (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: PesoTheme.light,
          home: Scaffold(backgroundColor: const Color(0xFFF8FAFB),
            body: Padding(padding: const EdgeInsets.all(16), child: entry.value)),
        )));
        await tester.pump(const Duration(seconds: 3));
        await base.shot(tester, key, 'admin_${entry.key}_${size.key}');
      });
    }
  }
}
