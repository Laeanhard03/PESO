// TEMPORARY visual-QA helper: About page "Project Developers" cards.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Landingpage/landingpage_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/adaptive_nav_bar.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  final sizes = {
    'desktop': const Size(1440, 1100),
    'tablet': const Size(800, 1500),
    'mobile': const Size(390, 2400),
  };
  for (final size in sizes.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final name = 'devs_${size.key}_${mode.name}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: PesoTheme.light,
            darkTheme: PesoTheme.dark,
            themeMode: mode,
            home: const LandingPage(),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 800));
        tester.widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar)).onTabSelected(4);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.scrollUntilVisible(
          find.text('Project Developers'),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
        await tester.pump(const Duration(milliseconds: 500));
        await base.shot(tester, key, name);
      });
    }
  }
}
