import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_settings_tab.dart';

void main() {
  Widget settingsPage({
    String selectedLanguage = 'English',
    ValueChanged<String>? onLanguageChanged,
    bool darkMode = false,
    ValueChanged<bool>? onDarkModeChanged,
    bool shareNsrpProfile = false,
    ValueChanged<bool>? onShareNsrpProfileChanged,
    ValueChanged<bool>? onEmailNotificationsChanged,
    ValueChanged<bool>? onAppNotificationsChanged,
    Future<void> Function(String, String)? onChangePassword,
    VoidCallback? onRestartResumeFlow,
    VoidCallback? onContactSupport,
    VoidCallback? onLogout,
    bool showHiddenControls = false,
  }) => MaterialApp(
    home: Scaffold(
      body: UserSettingsTab(
        selectedLanguage: selectedLanguage,
        onLanguageChanged: onLanguageChanged ?? (_) {},
        emailNotifications: true,
        onEmailNotificationsChanged: onEmailNotificationsChanged ?? (_) {},
        appNotifications: true,
        onAppNotificationsChanged: onAppNotificationsChanged ?? (_) {},
        darkMode: darkMode,
        onDarkModeChanged: onDarkModeChanged,
        shareNsrpProfile: shareNsrpProfile,
        onShareNsrpProfileChanged: onShareNsrpProfileChanged,
        onChangePassword: onChangePassword,
        onRestartResumeFlow: onRestartResumeFlow,
        onContactSupport: onContactSupport,
        onLogout: onLogout,
        translate: (value) => value,
        primary: const Color(0xFF16774E),
        textDark: Colors.black,
        textLight: Colors.grey,
        showShareNsrpToggle: showHiddenControls,
        showPesoChat: showHiddenControls,
      ),
    ),
  );

  for (final size in <Size>[
    const Size(360, 800),
    const Size(390, 844),
    const Size(768, 1024),
  ]) {
    testWidgets('workspace settings fit ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(settingsPage());
      await tester.pumpAndSettle();
      expect(find.text('Workspace Settings'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Language / Wika'), findsOneWidget);
      expect(find.text('Alerts & Privacy'), findsOneWidget);
      expect(find.text('Account & Security'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('settings actions update preferences and open account tools', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? selectedLanguage;
    bool? darkMode;
    bool? shareNsrpProfile;
    bool? emailNotifications;
    bool? appNotifications;
    String? changedFrom;
    String? changedTo;
    var restarted = 0;
    var contacted = 0;
    var loggedOut = 0;

    await tester.pumpWidget(
      settingsPage(
        onLanguageChanged: (value) => selectedLanguage = value,
        onDarkModeChanged: (value) => darkMode = value,
        onShareNsrpProfileChanged: (value) => shareNsrpProfile = value,
        onEmailNotificationsChanged: (value) => emailNotifications = value,
        onAppNotificationsChanged: (value) => appNotifications = value,
        onChangePassword: (current, next) async {
          changedFrom = current;
          changedTo = next;
        },
        onRestartResumeFlow: () => restarted++,
        onContactSupport: () => contacted++,
        onLogout: () => loggedOut++,
        // Hidden in the app by default; switched on here so their behaviour
        // stays covered.
        showHiddenControls: true,
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapVisible(find.byKey(const Key('settings-mode-dark')));
    await tapVisible(find.byKey(const Key('settings-language-Tagalog')));
    await tapVisible(find.byKey(const Key('settings-job-fair-alerts')));
    await tapVisible(find.byKey(const Key('settings-email-alerts')));
    await tapVisible(find.byKey(const Key('settings-share-nsrp-profile')));
    expect(darkMode, isTrue);
    expect(selectedLanguage, 'Tagalog');
    expect(appNotifications, isFalse);
    expect(emailNotifications, isFalse);
    expect(shareNsrpProfile, isTrue);

    final restartButton = find.byKey(const Key('settings-restart-resume-flow'));
    await tester.ensureVisible(restartButton);
    await tester.tap(restartButton);
    expect(restarted, 1);

    final privacyTile = find.byKey(const Key('settings-privacy-policy'));
    await tapVisible(privacyTile);
    expect(
      find.textContaining('PESO JOBKONEK — PRIVACY NOTICE (PROTOTYPE)'),
      findsOneWidget,
    );

    final passwordTile = find.byKey(const Key('settings-change-password'));
    await tapVisible(passwordTile);
    final currentPassword = find.byKey(const Key('settings-current-password'));
    await tester.ensureVisible(currentPassword);
    await tester.enterText(currentPassword, 'OldPassword1!');
    final newPassword = find.byKey(const Key('settings-new-password'));
    await tester.ensureVisible(newPassword);
    await tester.enterText(newPassword, 'NewPassword2!');
    final confirmPassword = find.byKey(const Key('settings-confirm-password'));
    await tester.ensureVisible(confirmPassword);
    await tester.enterText(confirmPassword, 'NewPassword2!');
    for (final (field, toggle) in <(String, String)>[
      (
        'settings-current-password',
        'settings-toggle-current-password-visibility',
      ),
      ('settings-new-password', 'settings-toggle-new-password-visibility'),
      (
        'settings-confirm-password',
        'settings-toggle-confirm-password-visibility',
      ),
    ]) {
      final toggleButton = find.byKey(Key(toggle));
      await tapVisible(toggleButton);
      expect(
        tester.widget<TextField>(find.byKey(Key(field))).obscureText,
        isFalse,
      );
      await tapVisible(toggleButton);
      expect(
        tester.widget<TextField>(find.byKey(Key(field))).obscureText,
        isTrue,
      );
    }
    final passwordSubmit = find.byKey(
      const Key('settings-submit-password-change'),
    );
    await tester.ensureVisible(passwordSubmit);
    await tester.tap(passwordSubmit);
    await tester.pumpAndSettle();
    expect(changedFrom, 'OldPassword1!');
    expect(changedTo, 'NewPassword2!');

    final helpTile = find.byKey(const Key('settings-help-support'));
    await tapVisible(helpTile);
    final contactButton = find.byKey(const Key('settings-contact-support'));
    await tapVisible(contactButton);
    expect(contacted, 1);

    final logoutButton = find.byKey(const Key('settings-log-out'));
    await tapVisible(logoutButton);
    expect(loggedOut, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('employer-share toggle and Contact PESO are hidden by default', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(settingsPage(onContactSupport: () {}));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-share-nsrp-profile')), findsNothing);
    expect(find.textContaining('verified Rodriguez employers'), findsNothing);

    final helpTile = find.byKey(const Key('settings-help-support'));
    await tester.ensureVisible(helpTile);
    await tester.tap(helpTile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-contact-support')), findsNothing);
    expect(find.textContaining('Montalban Municipal Hall'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
