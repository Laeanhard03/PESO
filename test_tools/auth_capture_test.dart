// TEMPORARY visual-QA helper.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/auth_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  final cases = <(String, Size, ThemeMode, Widget)>[
    ('login_desktop_light', const Size(1366, 900), ThemeMode.light, const AuthPage(initialIsLogin: true)),
    ('login_desktop_dark', const Size(1366, 900), ThemeMode.dark, const AuthPage(initialIsLogin: true)),
    ('login_phone_light', const Size(390, 1000), ThemeMode.light, const AuthPage(initialIsLogin: true)),
    ('login_phone_dark', const Size(390, 1000), ThemeMode.dark, const AuthPage(initialIsLogin: true)),
    ('register_desktop_light', const Size(1366, 1900), ThemeMode.light, const AuthPage(initialIsLogin: false)),
    ('register_phone_dark', const Size(390, 2100), ThemeMode.dark, const AuthPage(initialIsLogin: false)),
  ];
  for (final (name, size, mode, page) in cases) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
        home: page,
      )));
      await base.shot(tester, key, name);
    });
  }
}
