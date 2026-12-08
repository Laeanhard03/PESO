import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_account_tab.dart';
import 'package:peso_prototype/peso_ui/User/user_ai_profile_tab.dart';

void main() {
  Future<void> pumpAccount(
    WidgetTester tester, {
    required Future<void> Function(Map<String, dynamic>) onSave,
    VoidCallback? onEditNsrp,
  }) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserAccountTab(
            profile: const <String, dynamic>{
              'firstName': 'Example',
              'lastName': 'Applicant',
              'role': 'job_seeker',
              'residency': {'status': 'pending'},
            },
            documents: const <String, dynamic>{},
            primary: Colors.green,
            textDark: Colors.black,
            textLight: Colors.grey,
            onSave: onSave,
            onEditNsrp: onEditNsrp,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('pen on Barangay & Address edits it in place and saves', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    await pumpAccount(tester, onSave: (u) async => saved = u);

    final pen = find.byKey(const Key('profile-info-edit-1'));
    await tester.ensureVisible(pen);
    await tester.tap(pen);
    await tester.pumpAndSettle();
    // Stays on the profile: a small dialog, not the full edit page.
    expect(find.text('Edit barangay & address'), findsOneWidget);
    expect(find.byKey(const Key('account-save-profile')), findsNothing);

    await tester.tap(find.byKey(const Key('quick-edit-barangay')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mascap').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-edit-address')),
      'Block 12 Lot 5, Purok 3',
    );
    await tester.tap(find.byKey(const Key('quick-edit-save')));
    await tester.pumpAndSettle();

    expect(saved?['barangay'], 'Mascap');
    expect(saved?['address'], 'Block 12 Lot 5, Purok 3');
    expect(saved?['municipality'], 'Montalban');
    expect(find.text('Edit barangay & address'), findsNothing);
    expect(find.text('Mascap, Block 12 Lot 5, Purok 3'), findsOneWidget);
  });

  testWidgets('cancel restores the old value and saves nothing', (
    tester,
  ) async {
    var saves = 0;
    await pumpAccount(tester, onSave: (_) async => saves++);
    final pen = find.byKey(const Key('profile-info-edit-0'));
    await tester.ensureVisible(pen);
    await tester.tap(pen);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-edit-first-name')),
      'Changed',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saves, 0);
    final value = tester.widget<Text>(find.byKey(const Key('profile-info-value-0')));
    expect(value.data, 'Example Applicant');
  });

  testWidgets('pen on Target Roles & Skills opens the NSRP form', (
    tester,
  ) async {
    var opened = 0;
    await pumpAccount(
      tester,
      onSave: (_) async {},
      onEditNsrp: () => opened++,
    );
    final pen = find.byKey(const Key('profile-info-edit-4'));
    await tester.ensureVisible(pen);
    await tester.tap(pen);
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('tapping Documents in AI Profile lists resume and form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final name = TextEditingController(text: 'Job Seeker');
    final title = TextEditingController();
    final bio = TextEditingController();
    addTearDown(name.dispose);
    addTearDown(title.dispose);
    addTearDown(bio.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserAiProfileTab(
            nameController: name,
            titleController: title,
            bioController: bio,
            userSkills: const [],
            aiProfileData: const {},
            resumeData: const {},
            pesoFormData: const {},
            artifacts: const [
              {'id': 'r1', 'category': 'resume_builder', 'fileName': 'resume.pdf'},
              {'id': 'n1', 'category': 'nsrp_form', 'fileName': 'nsrp.pdf'},
            ],
            translate: (value) => value,
            primary: Colors.green,
            textDark: Colors.black,
            textLight: Colors.grey,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    final tile = find.byKey(const Key('ai-profile-documents-tile'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('ai-profile-documents-sheet'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Resume Builder PDF')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('NSRP Form 1 PDF')),
      findsOneWidget,
    );
  });
}
