import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/auth_ui.dart';
import 'package:peso_prototype/peso_services/app_install_mode.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/design_tokens.dart';

void main() {
  // These cases check the website layout; the installed app has its own
  // sign-in screen, covered at the end of auth_responsive_ui_test.dart.
  setUp(() => AppInstallMode.debugOverride = false);
  tearDown(() => AppInstallMode.debugOverride = null);

  for (final size in <Size>[
    const Size(360, 800),
    const Size(768, 1024),
    const Size(1366, 900),
  ]) {
    testWidgets('registration card fits ${size.width.toInt()}px viewport', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: AuthPage(initialIsLogin: false)),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Create your account'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Create your account')).style?.color,
        PesoTokens.textPrimary,
        reason: 'Registration follows the light theme instead of a fixed dark card.',
      );
      expect(find.text('Enter your real name'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
