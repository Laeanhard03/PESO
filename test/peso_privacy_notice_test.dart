import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/privacy_notice.dart';
import 'package:peso_prototype/peso_ui/Login_register_pages/register_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/design_tokens.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';

void main() {
  test('prototype privacy notice covers required processing disclosures', () {
    expect(pesoPrivacyNoticeVersion, 'prototype-2026-12-14-chatgpt-worker');
    expect(pesoPrivacyNoticeText, contains('PRIVACY NOTICE (PROTOTYPE)'));
    expect(pesoPrivacyNoticeText, contains('Municipality of Rodriguez'));
    expect(pesoPrivacyNoticeText, contains('Data Protection Officer'));
    expect(pesoPrivacyNoticeText, contains('sensitive personal information'));
    expect(pesoPrivacyNoticeText, contains('Google Gemini'));
    expect(pesoPrivacyNoticeText, contains('reads their page images'));
    expect(pesoPrivacyNoticeText, contains('not OCR-redacted'));
    expect(
      pesoPrivacyNoticeText,
      contains('does not use OCR or a local resume-field extractor'),
    );
    expect(
      pesoPrivacyNoticeText,
      contains(
        'ChatGPT through the hosted JobKonek worker for resume/NSRP extraction',
      ),
    );
    expect(
      pesoPrivacyNoticeText,
      contains('saved to your profile for job recommendations'),
    );
    expect(
      pesoPrivacyNoticeText,
      contains('Only supported work-related information'),
    );
    expect(pesoPrivacyNoticeText, contains('WHO MAY RECEIVE'));
    expect(pesoPrivacyNoticeText, contains('records-retention'));
    expect(pesoPrivacyNoticeText, contains('YOUR RIGHTS'));
    expect(pesoPrivacyNoticeText, contains('National Privacy Commission'));
    expect(
      pesoPrivacyNoticeText,
      contains('Do not enter real applicant information'),
    );
  });

  test('terms clearly separate advisory matching from official decisions', () {
    expect(pesoTermsAndConditionsText, contains('do not guarantee'));
    expect(
      pesoTermsAndConditionsText,
      contains('not a substitute for the Municipality'),
    );
  });

  testWidgets('registration consent text and links contrast in both modes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final isLight in [true, false]) {
      // The form now follows the app theme, so each mode is checked by
      // pumping the real light or dark JobKonek theme.
      await tester.pumpWidget(
        MaterialApp(
          theme: isLight ? PesoTheme.light : PesoTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RegisterForm(
                pesoGreen: const Color(0xFF236349),
                isLight: isLight,
                onSwitchToLogin: () {},
                onProceedToOnboarding: (_) {},
                onEmailVerificationRequired: (_) {},
              ),
            ),
          ),
        ),
      );

      final expectedTitleColor = isLight
          ? PesoTokens.textPrimary
          : PesoTheme.darkText;
      final expectedSubtitleColor = isLight
          ? PesoTokens.textMuted
          : PesoTheme.darkTextMuted;
      expect(
        tester
            .widget<Text>(find.textContaining('I consent to processing'))
            .style
            ?.color,
        expectedTitleColor,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining('AI-assisted compatibility is advisory'),
            )
            .style
            ?.color,
        expectedSubtitleColor,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining('I agree to the Terms and Conditions'),
            )
            .style
            ?.color,
        expectedTitleColor,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining('Required before creating an account'),
            )
            .style
            ?.color,
        expectedSubtitleColor,
      );

      final termsLink = tester.widget<TextButton>(
        find.descendant(
          of: find.byKey(const Key('registration-terms-link')),
          matching: find.byType(TextButton),
        ),
      );
      final expectedLinkColor = isLight
          ? PesoTokens.brandGreen
          : PesoTheme.darkLink;
      expect(
        termsLink.style?.foregroundColor?.resolve(<WidgetState>{}),
        expectedLinkColor,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }

    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Terms and Privacy Notice are independently accessible without accepting consent',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RegisterForm(
                pesoGreen: const Color(0xFF236349),
                isLight: false,
                onSwitchToLogin: () {},
                onProceedToOnboarding: (_) {},
                onEmailVerificationRequired: (_) {},
              ),
            ),
          ),
        ),
      );
      final termsLink = find.byKey(const Key('registration-terms-link'));
      final privacyLink = find.byKey(const Key('registration-privacy-link'));
      expect(termsLink, findsOneWidget);
      expect(privacyLink, findsOneWidget);
      final checkboxes = find.byType(CheckboxListTile);
      expect(checkboxes, findsNWidgets(2));
      final passwordField = find.byKey(
        const Key('registration-password-field'),
      );
      final confirmPasswordField = find.byKey(
        const Key('registration-confirm-password-field'),
      );
      final passwordTop = tester.getTopLeft(passwordField).dy;
      final confirmPasswordTop = tester.getTopLeft(confirmPasswordField).dy;
      final dataConsentTop = tester.getTopLeft(checkboxes.first).dy;
      final termsTop = tester.getTopLeft(checkboxes.last).dy;
      expect(passwordTop, lessThan(confirmPasswordTop));
      expect(confirmPasswordTop, lessThan(dataConsentTop));
      expect(dataConsentTop, lessThan(termsTop));
      expect(
        find.ancestor(
          of: find.text('Continue with Google'),
          matching: find.byType(ShaderMask),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(termsLink);
      await tester.pumpAndSettle();
      await tester.tap(termsLink);
      await tester.pumpAndSettle();
      expect(find.text('Terms and Conditions'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(checkboxes.first).value, false);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(privacyLink);
      await tester.pumpAndSettle();
      await tester.tap(privacyLink);
      await tester.pumpAndSettle();
      expect(find.text('Privacy Notice'), findsOneWidget);
      expect(find.textContaining('PRIVACY NOTICE (PROTOTYPE)'), findsWidgets);
      expect(tester.widget<CheckboxListTile>(checkboxes.at(0)).value, false);
      expect(tester.widget<CheckboxListTile>(checkboxes.at(1)).value, false);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
