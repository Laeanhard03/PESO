// TEMPORARY visual-QA helper.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_account_tab.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  final cases = <(String, Size, ThemeMode, bool)>[
    ('account_desktop_light', const Size(1366, 1000), ThemeMode.light, false),
    ('account_phone_dark', const Size(390, 1500), ThemeMode.dark, false),
    ('account_edit_desktop_dark', const Size(1366, 1500), ThemeMode.dark, true),
    ('account_edit_phone_light', const Size(390, 2600), ThemeMode.light, true),
  ];
  for (final (name, size, mode, edit) in cases) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: PesoTheme.light,
            darkTheme: PesoTheme.dark,
            themeMode: mode,
            home: Scaffold(
              body: UserAccountTab(
                profile: const <String, dynamic>{
                  'firstName': 'Maria',
                  'lastName': 'Santos',
                  'email': 'maria.santos@example.test',
                  'displayName': 'Maria Santos',
                  'role': 'job_seeker',
                  'emailVerified': true,
                  'barangay': 'San Jose',
                  'address': '12 Example Street',
                  'educationLevel': 'BS Information Technology',
                  'targetRoles': ['Encoder', 'Office clerk'],
                  'residency': {'status': 'pending'},
                  'providerIds': ['password'],
                },
                documents: const <String, dynamic>{
                  'resumeSubmitted': true,
                  'formSubmitted': false,
                },
                primary: const Color(0xFF006D37),
                textDark: Colors.black,
                textLight: Colors.grey,
                onSave: (_) async {},
                onCreateResume: () {},
                onEditNsrp: () {},
                onReviewAi: () {},
                onReplaceResume: () async => true,
                onUploadPhoto: () async {},
                onChooseAvatar: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      if (edit) {
        await tester.tap(
          find.byKey(const Key('profile-info-edit-0')),
          warnIfMissed: false,
        );
      }
      await base.shot(tester, key, name);
    });
  }
}
