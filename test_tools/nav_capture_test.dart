// TEMPORARY visual-QA helper.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_ui.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final menu in [false, true]) {
      if (menu && mode == ThemeMode.dark) continue;
      final name = 'nav_mobile_${mode.name}${menu ? '_menu' : ''}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
          home: const UserProfile(),
        )));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.descendant(
          of: find.byKey(const Key('jobseeker-mobile-navigation')),
          matching: find.text('Outcomes')));
        await tester.pump(const Duration(milliseconds: 400));
        if (menu) {
          await tester.tap(find.byTooltip('Open account menu'));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await base.shot(tester, key, name);
      });
    }
  }
}
