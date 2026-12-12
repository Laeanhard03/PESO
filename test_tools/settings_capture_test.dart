// TEMPORARY visual-QA helper.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_settings_tab.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  for (final size in {'mobile': const Size(390, 2000), 'desktop': const Size(1280, 1700)}.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final name = 'settings_${size.key}_${mode.name}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
          home: Scaffold(body: UserSettingsTab(
            selectedLanguage: 'English', onLanguageChanged: (_) {},
            emailNotifications: false, onEmailNotificationsChanged: (_) {},
            appNotifications: true, onAppNotificationsChanged: (_) {},
            darkMode: mode == ThemeMode.dark, onDarkModeChanged: (_) {},
            onChangePassword: (a, b) async {}, onRestartResumeFlow: () {}, onLogout: () {},
            translate: (v) => v, primary: const Color(0xFF006D37), textDark: Colors.black, textLight: Colors.grey,
          )),
        )));
        if (size.key == 'mobile' && mode == ThemeMode.light) {
          await tester.tap(find.byKey(const Key('settings-help-support')));
          await tester.pumpAndSettle();
        }
        await base.shot(tester, key, name);
      });
    }
  }
}
