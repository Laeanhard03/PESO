import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/auth_ui.dart';
import 'package:peso_prototype/peso_services/app_install_mode.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/reusable_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';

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
    testWidgets('authentication card fits ${size.width.toInt()}px viewport', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: AuthPage(initialIsLogin: true)),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('auth-video-background')),
        findsOneWidget,
      );
      final formCard = tester.widget<Container>(
        find.byKey(const ValueKey<String>('auth-form-card')),
      );
      expect((formCard.decoration! as BoxDecoration).color!.a, lessThan(1));
      // Desktop shows the photo brand panel beside the form; phones and
      // tablets show a compact brand header above a single form card.
      final split = size.width >= 900;
      expect(
        find.byKey(const ValueKey<String>('auth-brand-panel')),
        split ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('auth-compact-brand-header')),
        split ? findsNothing : findsOneWidget,
      );
      if (split) {
        expect(
          find.text('Trabaho sa PESO,\nBayan ng Montalban.'),
          findsOneWidget,
        );
      }
      expect(find.text('Sign in'), findsOneWidget);
      final googleButton = find.ancestor(
        of: find.text('Continue with Google'),
        matching: find.byType(OutlinedButton),
      );
      expect(googleButton, findsOneWidget);
      final fieldSize = tester.getSize(find.byType(TextField).first);
      final googleButtonSize = tester.getSize(googleButton);
      expect(
        (googleButtonSize.width - fieldSize.width).abs(),
        lessThan(1.5),
        reason: 'Google sign-in should align to the full login-field width',
      );
      final googleContent = find.byKey(
        const ValueKey<String>('google-sign-in-content'),
      );
      expect(googleContent, findsOneWidget);
      expect(
        (tester.getCenter(googleContent).dx - tester.getCenter(googleButton).dx)
            .abs(),
        lessThan(2),
        reason: 'Google icon and label should be centered inside the button',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('registration screen keeps the brand header on tablets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: AuthPage(initialIsLogin: false)),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Create your account'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('auth-video-background')),
      findsOneWidget,
    );
    final formCard = tester.widget<Container>(
      find.byKey(const ValueKey<String>('auth-form-card')),
    );
    expect((formCard.decoration! as BoxDecoration).color!.a, lessThan(1));
    expect(
      find.byKey(const ValueKey<String>('auth-compact-brand-header')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final inApp in [true, false]) {
    testWidgets(
      'sign in ${inApp ? 'in the app has no site navigation or footer' : 'on the website keeps them'}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        AppInstallMode.debugOverride = inApp;
        addTearDown(() => AppInstallMode.debugOverride = null);

        await tester.pumpWidget(const MaterialApp(home: AuthPage()));
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 200));

        final expected = inApp ? findsNothing : findsOneWidget;
        expect(find.byType(GlobalNavBar), expected);
        await tester.scrollUntilVisible(
          find.text('Continue with Google'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byType(GlobalFooter, skipOffstage: false), expected);
        expect(find.text('Sign in'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('app sign-in screen fits phones in light and dark mode', (
    tester,
  ) async {
    AppInstallMode.debugOverride = true;
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(768, 1024),
    ]) {
      for (final theme in [PesoTheme.light, PesoTheme.dark]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const AuthPage()),
        );
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.byKey(const ValueKey<String>('app-auth')), findsOneWidget);
        expect(find.text('Sign in'), findsOneWidget);
        expect(find.byType(GlobalNavBar), findsNothing);
        expect(tester.takeException(), isNull, reason: '$size');

        // Create an account opens registration on the same screen.
        final create = find.text('Create an account');
        await tester.ensureVisible(create);
        await tester.tap(create);
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.text('Create your account'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size register');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    tester.view.reset();
  });
}
