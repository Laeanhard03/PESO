// TEMPORARY visual-QA helper for the admin redesign. Delete with test_tools/.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/peso_desk.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_account_pages.dart';
import 'package:peso_prototype/peso_ui/Admin/peso_desk_section.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

class _Api implements PesoDeskApi {
  @override
  Future<PesoDeskInfo> load() async => PesoDeskInfo.fallback;
  @override
  Future<PesoDeskInfo> save(PesoDeskInfo desk) async => desk;
}

void main() {
  setUpAll(base.loadFonts);
  final pages = <String, Widget>{
    'desk': PesoDeskSection(api: _Api()),
    'account': AdminProfileSection(
      displayName: 'PESO Administrator', email: 'admin@example.test', uid: 'admin-uid',
      emailVerified: true, signInProvider: 'google.com', onDeleteAccount: () async {}, onSignOut: () async {}),
  };
  for (final size in {'phone': const Size(390, 1500), 'desktop': const Size(1100, 1000)}.entries) {
    for (final page in pages.entries) {
      testWidgets('admin_${page.key}_${size.key}', (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: PesoTheme.light,
          home: Scaffold(backgroundColor: const Color(0xFFF8FAFB),
            body: Padding(padding: const EdgeInsets.all(20), child: page.value)))));
        await tester.pumpAndSettle();
        await base.shot(tester, key, 'admin_${page.key}_${size.key}');
      });
    }
  }
}
