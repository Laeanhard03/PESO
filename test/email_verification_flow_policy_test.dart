import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Firebase verification sends use a persisted device-level throttle', () {
    final source = File('lib/peso_services/auth_service.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final start = source.indexOf(
      'static Future<void> sendEmailVerification() async {',
    );
    final end = source.indexOf(
      'static Future<bool> reloadCurrentUserVerification()',
      start,
    );
    expect(start, isNonNegative);
    expect(end, greaterThan(start));
    final method = source.substring(start, end);
    final throttle = File('lib/peso_logic/email_verification_throttle.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');

    expect(method, contains('_verificationEmailThrottle.send('));
    expect(method, contains("error.code == 'too-many-requests'"));
    expect(method, isNot(contains('await user.sendEmailVerification();')));
    expect(source, contains('SharedPreferencesAsync'));
    expect(source, contains('peso_auth_email_verification_device_cooldown'));
    expect(throttle, contains('Duration(minutes: 15)'));
  });

  test('resend UI is single-flight, cooldown-aware and does not show raw Firebase errors', () {
    final source = File('lib/peso_ui/Login_register_pages/auth_ui.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final start = source.indexOf(
      'Future<void> _resendVerificationEmail({bool automatic = false}) async {',
    );
    final end = source.indexOf('Future<void> _checkEmailVerification()', start);
    expect(start, isNonNegative);
    expect(end, greaterThan(start));
    final method = source.substring(start, end);

    expect(
      method,
      contains(
        '_sendingVerification ||\n        _verificationCooldownRemaining > Duration.zero',
      ),
    );
    expect(
      method.indexOf('setState(() => _sendingVerification = true)'),
      lessThan(method.indexOf('await AuthService.sendEmailVerification()')),
    );
    expect(method, contains('AuthService.verificationErrorMessage(error)'));
    expect(method, contains('_refreshVerificationCooldown()'));
    expect(
      source,
      contains(r"'Resend available in ${_verificationCooldownLabel()}'"),
    );
    expect(source, contains('_verificationCooldownRemaining > Duration.zero'));
  });

  test('registration preserves the account and displays a safe rate-limit explanation', () {
    final source = File('lib/peso_ui/Login_register_pages/register_ui.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final service = File('lib/peso_services/auth_service.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(service, contains("case 'too-many-requests':"));
    expect(
      source,
      contains(
        'verificationError = AuthService.verificationErrorMessage(error);',
      ),
    );
    expect(
      source,
      contains(r'verification email could not be sent: $verificationError'),
    );
    expect(source, contains('widget.onEmailVerificationRequired('));
  });

  test('verified registration advances to residency and exposes setup failures there', () {
    final source = File('lib/peso_ui/Login_register_pages/auth_ui.dart')
        .readAsStringSync().replaceAll('\r\n', '\n');
    final verificationStart = source.indexOf(
      'Future<void> _verifyAndContinue({',
    );
    final verificationEnd = source.indexOf(
      'Future<void> _saveResidencyAndContinue() async {',
      verificationStart,
    );
    expect(verificationStart, isNonNegative);
    expect(verificationEnd, greaterThan(verificationStart));
    final verification = source.substring(verificationStart, verificationEnd);

    final residencyStart = source.indexOf(
      'Future<void> _saveResidencyAndContinue() async {',
    );
    final residencyEnd = source.indexOf(
      'Future<void> _saveRegistrationAvatar(',
      residencyStart,
    );
    expect(residencyStart, isNonNegative);
    expect(residencyEnd, greaterThan(residencyStart));
    final residency = source.substring(residencyStart, residencyEnd);

    expect(
      source,
      contains(
        'enum AuthView { login, register, emailVerification, residency, onboarding }',
      ),
    );
    expect(verification, contains('_currentView = AuthView.residency;'));
    expect(verification, isNot(contains('PesoApiClient.savePrivacyConsent(')));
    expect(residency, contains('PesoApiClient.savePrivacyConsent('));
    expect(residency, contains('PesoApiClient.updateAccountResidency('));
    expect(
      residency,
      contains('Your email is verified, but account setup could not finish'),
    );
  });
}
