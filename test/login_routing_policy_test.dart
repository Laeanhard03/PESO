import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'login exposes no admin keyword and uses authenticated role routing',
    () {
      final loginSource = File('lib/peso_ui/Login_register_pages/login_ui.dart')
          .readAsStringSync().replaceAll('\r\n', '\n');

      expect(loginSource, isNot(contains('Admin Keyword')));
      expect(loginSource, isNot(contains('shouldOpenAdminAuthenticationGate')));
      expect(loginSource, contains('AuthService.signInWithEmail'));
      expect(loginSource, contains('AuthService.getCurrentUserRole'));
      expect(loginSource, contains('shouldOpenAdminArea(role)'));
    },
  );

  test('email/password sign-in cannot continue before email verification', () {
    final loginSource = File('lib/peso_ui/Login_register_pages/login_ui.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final loginStart = loginSource.indexOf('Future<void> _loginUser() async {');
    final googleStart = loginSource.indexOf(
      'Future<void> _loginWithGoogle() async {',
    );
    expect(loginStart, isNonNegative);
    expect(googleStart, greaterThan(loginStart));

    final emailLogin = loginSource.substring(loginStart, googleStart);
    expect(emailLogin, contains('!credential.user!.emailVerified'));
    expect(emailLogin, contains('onEmailVerificationRequired'));
    expect(
      emailLogin.indexOf('!credential.user!.emailVerified'),
      lessThan(emailLogin.indexOf('await _openUserArea()')),
    );
    expect(loginSource, contains('AuthService.getCurrentUserRole'));
  });

  test('new applicants remain signed in after registration and can explicitly switch to login', () {
    final authService = File('lib/peso_services/auth_service.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final registerSource = File(
      'lib/peso_ui/Login_register_pages/register_ui.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final authPageSource = File('lib/peso_ui/Login_register_pages/auth_ui.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');

    expect(authService, contains('_auth.createUserWithEmailAndPassword('));
    expect(registerSource, contains('AuthService.registerWithEmail('));
    expect(registerSource, contains('widget.onEmailVerificationRequired('));
    expect(
      authPageSource,
      contains('You can continue only after the address is verified.'),
    );
    expect(authPageSource, contains('I verified my email'));
    expect(authPageSource, contains('Use a different account'));
    expect(authPageSource, contains('await AuthService.signOut();'));
    expect(authPageSource, contains('? AuthView.register\n                        : AuthView.login;'));
  });
}
