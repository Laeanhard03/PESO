import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:peso_prototype/peso_services/app_install_mode.dart';
import 'package:peso_prototype/peso_services/auth_session_gate.dart';
import 'package:peso_prototype/peso_services/onboarding_preferences.dart';
import 'package:peso_prototype/peso_ui/Onboarding/app_onboarding.dart';
import 'package:peso_prototype/peso_ui/Onboarding/peso_splash_screen.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_settings_tab.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/auth_ui.dart';
import 'package:peso_prototype/peso_ui/Landingpage/landingpage_ui.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  tearDown(() {
    AppInstallMode.debugOverride = null;
    OnboardingPreferences.debugReset();
  });

  void phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<List<OnboardingExit>> pumpOnboarding(
    WidgetTester tester, {
    bool replay = false,
    ThemeData? theme,
  }) async {
    final exits = <OnboardingExit>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? PesoTheme.light,
        home: AppOnboarding(
          key: UniqueKey(),
          replay: replay,
          onExit: exits.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return exits;
  }

  testWidgets('finishing the intro is remembered after the app restarts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    OnboardingPreferences.debugReset();
    expect(await OnboardingPreferences.hasSeen(), isFalse);
    await OnboardingPreferences.markSeen();
    // A fresh app session reads the flag back from device storage.
    OnboardingPreferences.debugReset();
    expect(await OnboardingPreferences.hasSeen(), isTrue);
  });

  testWidgets('every step has Next/Previous, dots and swipe', (tester) async {
    phone(tester);
    final exits = await pumpOnboarding(tester);
    final total = kOnboardingPages.length;

    expect(find.text('1. Scan or Build Resume & NSRP Form 1'), findsOneWidget);
    expect(find.text('Step 1 of $total'), findsOneWidget);
    expect(find.bySemanticsLabel('Page 1 of $total'), findsOneWidget);
    // No Previous action on the first step.
    final previous = find.byKey(const ValueKey('onboarding-previous'));
    expect(
      tester
          .widget<IgnorePointer>(
            find
                .ancestor(of: previous, matching: find.byType(IgnorePointer))
                .first,
          )
          .ignoring,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pumpAndSettle();
    expect(find.text('2. Smart AI Job Matching'), findsOneWidget);
    expect(find.text('Step 2 of $total'), findsOneWidget);

    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('1. Scan or Build Resume & NSRP Form 1'), findsOneWidget);

    // Swipe left goes forward.
    await tester.fling(
      find.byKey(const ValueKey('onboarding-pages')),
      const Offset(-300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of $total'), findsOneWidget);

    // Walk to the end with Next.
    for (var step = 2; step < total; step++) {
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('3. Apply & Track Status'), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding-skip')), findsNothing);
    expect(find.byKey(const ValueKey('onboarding-next')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('onboarding-get-started')));
    await tester.pumpAndSettle();
    expect(exits, [OnboardingExit.signIn]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Skip jumps to the last step, which has Get Started', (
    tester,
  ) async {
    phone(tester, const Size(360, 640));
    final exits = await pumpOnboarding(tester);
    expect(kOnboardingPages.length, 3);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await tester.pumpAndSettle();
    expect(find.text('3. Apply & Track Status'), findsOneWidget);
    expect(find.text('Step 3 of 3'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('onboarding-get-started')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('onboarding-get-started')));
    await tester.pumpAndSettle();
    expect(exits, [OnboardingExit.signIn]);

    // Get Started only fires once even if tapped twice.
    await tester.tap(find.byKey(const ValueKey('onboarding-get-started')));
    await tester.pumpAndSettle();
    expect(exits, [OnboardingExit.signIn]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every slide marks its data as a sample and uses app labels', (
    tester,
  ) async {
    phone(tester);
    await pumpOnboarding(tester);
    for (var step = 0; step < kOnboardingPages.length; step++) {
      expect(find.text('Sample'), findsWidgets, reason: 'step ${step + 1}');
      if (step < kOnboardingPages.length - 1) {
        await tester.tap(find.byKey(const ValueKey('onboarding-next')));
        await tester.pumpAndSettle();
      }
    }
    // The finished tracker shows the app's real statuses.
    expect(find.text('1. Saved'), findsOneWidget);
    expect(find.text('2. Sent to PESO'), findsOneWidget);
    expect(find.text('3. Wait for PESO'), findsOneWidget);
    expect(find.textContaining('Under review'), findsNothing);
    expect(find.textContaining('Complete'), findsNothing);
  });

  testWidgets('fits small phones, tablets and dark mode', (tester) async {
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(844, 390),
      Size(1024, 1366),
    ]) {
      for (final theme in [PesoTheme.light, PesoTheme.dark]) {
        phone(tester, size);
        await pumpOnboarding(tester, theme: theme);
        for (var step = 1; step < kOnboardingPages.length; step++) {
          await tester.tap(find.byKey(const ValueKey('onboarding-next')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size step $step');
        }
      }
    }
  });

  testWidgets('replay ends with Done and Skip leaves', (tester) async {
    phone(tester);
    final exits = await pumpOnboarding(tester, replay: true);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await tester.pumpAndSettle();
    expect(exits, [OnboardingExit.browse]);

    final second = await pumpOnboarding(tester, replay: true);
    for (var step = 1; step < kOnboardingPages.length; step++) {
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('onboarding-get-started')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('onboarding-done')));
    expect(second, [OnboardingExit.browse]);
  });

  testWidgets('installed app: splash, then the guide, every signed-out open', (
    tester,
  ) async {
    phone(tester);
    AppInstallMode.debugOverride = true;
    OnboardingPreferences.debugReset(seen: false);
    await tester.pumpWidget(
      MaterialApp(theme: PesoTheme.light, home: const AuthSessionGate()),
    );
    expect(find.byType(PesoSplashScreen), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.semanticLabel == 'PESO Montalban official seal',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('peso-splash-progress')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 5050));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('app-onboarding')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('onboarding-get-started')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.byKey(const ValueKey('app-onboarding')), findsNothing);
    expect(await OnboardingPreferences.hasSeen(), isTrue);

    // Opening the app again while signed out shows the guide again.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(theme: PesoTheme.light, home: const AuthSessionGate()),
    );
    await tester.pump(const Duration(milliseconds: 5050));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('app-onboarding')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('onboarding-get-started')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    // The app has no landing page: signed-out people go to sign in.
    expect(find.byType(AuthPage), findsOneWidget);
    expect(find.byType(LandingPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('splash shows the seal, the three app features and a loader', (
    tester,
  ) async {
    phone(tester, const Size(320, 568));
    for (final theme in [PesoTheme.light, PesoTheme.dark]) {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const PesoSplashScreen()),
      );
      await tester.pump(const Duration(milliseconds: 4500));
      for (final label in ['Resume & NSRP', 'AI job match', 'Apply & track']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('JobKonek'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('splash is centred on the whole screen width', (tester) async {
    phone(tester, const Size(1080, 1920));
    await tester.pumpWidget(
      MaterialApp(theme: PesoTheme.light, home: const PesoSplashScreen()),
    );
    await tester.pump(const Duration(milliseconds: 4500));
    expect(tester.getCenter(find.text('JobKonek')).dx, closeTo(540, 1));
  });

  testWidgets('website in a browser tab never shows the app intro', (
    tester,
  ) async {
    phone(tester);
    AppInstallMode.debugOverride = false;
    OnboardingPreferences.debugReset(seen: false);
    await tester.pumpWidget(
      MaterialApp(theme: PesoTheme.light, home: const AuthSessionGate()),
    );
    await tester.pump(const Duration(milliseconds: 5050));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('app-onboarding')), findsNothing);
    expect(find.byType(PesoSplashScreen), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Settings can replay the introduction', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: PesoTheme.light,
        home: Scaffold(
          body: UserSettingsTab(
            selectedLanguage: 'English',
            onLanguageChanged: (_) {},
            emailNotifications: true,
            onEmailNotificationsChanged: (_) {},
            appNotifications: true,
            onAppNotificationsChanged: (_) {},
            darkMode: false,
            translate: (value) => value,
            primary: const Color(0xFF006D37),
            textDark: Colors.black,
            textLight: Colors.grey,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final help = find.byKey(const Key('settings-help-support'));
    await tester.ensureVisible(help);
    await tester.tap(help);
    await tester.pumpAndSettle();
    final replay = find.byKey(const Key('settings-replay-intro'));
    await tester.ensureVisible(replay);
    await tester.tap(replay);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-onboarding')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-onboarding')), findsNothing);
    expect(find.byKey(const Key('settings-help-support')), findsOneWidget);
  });
}
