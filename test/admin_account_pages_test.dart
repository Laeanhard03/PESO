import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_account_pages.dart';

void main() {
  group('AdminProfileSection', () {
    testWidgets(
      'shows a destructive confirmation before deleting the account',
      (tester) async {
        var deleteCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AdminProfileSection(
                displayName: 'PESO Administrator',
                email: 'admin@example.test',
                uid: 'admin-uid',
                emailVerified: true,
                signInProvider: 'google.com',
                onDeleteAccount: () async {
                  deleteCalls++;
                },
              ),
            ),
          ),
        );

        expect(find.text('Security and session'), findsOneWidget);
        expect(find.text('admin@example.test'), findsOneWidget);
        expect(find.text('Delete your account'), findsOneWidget);
        expect(deleteCalls, 0);

        await tester.ensureVisible(find.text('Delete your account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete your account'));
        await tester.pumpAndSettle();

        expect(find.text('Delete your administrator account?'), findsOneWidget);
        expect(
          find.textContaining(
            'Firebase Authentication account and PESO profile',
          ),
          findsOneWidget,
        );
        expect(deleteCalls, 0);

        await tester.tap(find.text('Delete my account'));
        await tester.pumpAndSettle();

        expect(deleteCalls, 1);
        expect(find.text('Delete your administrator account?'), findsNothing);
      },
    );

    testWidgets('canceling the confirmation does not delete the account', (
      tester,
    ) async {
      var deleteCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminProfileSection(
              displayName: 'PESO Administrator',
              email: 'admin@example.test',
              uid: 'admin-uid',
              emailVerified: true,
              signInProvider: 'google.com',
              onDeleteAccount: () async {
                deleteCalls++;
              },
            ),
          ),
        ),
      );

      await tester.ensureVisible(find.text('Delete your account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete your account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(deleteCalls, 0);
      expect(find.text('Security and session'), findsOneWidget);
    });
  });

  // Settings and Profile were merged into one My Account page.
  group('My Account session', () {
    Widget account({Future<void> Function()? onSignOut}) => MaterialApp(
      home: Scaffold(
        body: AdminProfileSection(
          displayName: 'PESO Administrator',
          email: 'admin@example.test',
          uid: 'admin-uid',
          emailVerified: true,
          signInProvider: 'google.com',
          onDeleteAccount: () async {},
          onSignOut: onSignOut,
        ),
      ),
    );

    testWidgets('shows sign-in and security details in one place', (
      tester,
    ) async {
      await tester.pumpWidget(account(onSignOut: () async {}));
      expect(find.text('Security and session'), findsOneWidget);
      expect(find.text('Email verification'), findsOneWidget);
      expect(find.text('Authorization source'), findsOneWidget);
      expect(find.text('Danger zone'), findsOneWidget);
    });

    testWidgets('sign-out control invokes the supplied session action', (
      tester,
    ) async {
      var signOutCalls = 0;
      await tester.pumpWidget(
        account(
          onSignOut: () async {
            signOutCalls++;
          },
        ),
      );

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(signOutCalls, 1);
    });
  });
}
