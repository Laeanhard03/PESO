import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/register_ui.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/auth_ui.dart';
import 'package:peso_prototype/peso_ui/User/user_account_tab.dart';

void main() {
  for (final width in [390.0, 1200.0]) {
    testWidgets('Registration Montalban barangays width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RegisterForm(
                pesoGreen: Colors.green,
                isLight: true,
                onSwitchToLogin: () {},
                onProceedToOnboarding: (_) {},
                onEmailVerificationRequired: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('registration-residency-barangay')), findsNothing);
      final address = TextEditingController();
      addTearDown(address.dispose);
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: StatefulBuilder(
                builder: (context, update) => RegistrationResidencyFields(
                  barangay: selected,
                  addressController: address,
                  enabled: true,
                  onBarangayChanged: (value) => update(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dropdown = find.byKey(const Key('registration-residency-barangay'));
      expect(dropdown, findsOneWidget);
      expect(find.text('Barangay (required)'), findsOneWidget);
      expect(find.textContaining('Selecting a barangay does not verify residency'), findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(find.text('Balite'), findsWidgets);
      await tester.tap(find.text('Balite').last);
      await tester.pumpAndSettle();
      expect(selected, 'Balite');
      await tester.enterText(
        find.byKey(const Key('registration-residency-address')),
        'Example Street',
      );
      expect(address.text, 'Example Street');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('My Account saved documents and actions', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserAccountTab(
            profile: const <String, dynamic>{
              'firstName': 'Example',
              'lastName': 'Applicant',
              'email': 'example@example.test',
              'displayName': 'Example Applicant',
              'role': 'job_seeker',
              'barangay': 'San Jose',
              'address': 'Example Street',
              'residency': {'status': 'pending'},
            },
            documents: const <String, dynamic>{
              'resumeSubmitted': true,
              'formSubmitted': false,
            },
            primary: Colors.green,
            textDark: Colors.black,
            textLight: Colors.grey,
            onSave: (updates) async {
              saved = Map<String, dynamic>.from(updates);
            },
            onCreateResume: () {},
            onEditNsrp: () {},
            onReviewAi: () {},
            onReplaceResume: () async => true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Personal information'), findsOneWidget);
    expect(find.byKey(const Key('profile-info-value-0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-section-activity')));
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('Applicant documents'), findsOneWidget);
    expect(find.textContaining('Resume: Submitted'), findsOneWidget);
    expect(find.text('Complete / edit NSRP'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-section-statistics')));
    await tester.pumpAndSettle();
    expect(find.text('Submitted documents'), findsOneWidget);
    expect(find.text('Verified contacts'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-section-account')));
    await tester.pumpAndSettle();
    expect(find.text('Change password'), findsNothing);

    final updateButton = find.byKey(const Key('update-profile-information'));
    await tester.ensureVisible(updateButton);
    await tester.pump();
    await tester.tap(updateButton);
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('Change password'), findsOneWidget);
    final firstName = find.byKey(const Key('account-first-name'));
    await tester.ensureVisible(firstName);
    await tester.enterText(firstName, 'Updated');
    final saveButton = find.byKey(const Key('account-save-profile'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(saved?['firstName'], 'Updated');
    expect(find.byKey(const Key('profile-info-value-0')), findsOneWidget);
    expect(find.text('Updated Applicant'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
