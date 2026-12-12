import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/resume_ai_autofill.dart';

void main() {
  Future<bool?> openConsent(WidgetTester tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await askResumeAiConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answer;
  }

  testWidgets('consent names RA 10173 and saying no keeps the AI out', (
    tester,
  ) async {
    await openConsent(tester);
    expect(find.textContaining('RA 10173'), findsWidgets);
    expect(find.textContaining('height or civil status'), findsOneWidget);
    await tester.tap(find.text('No, I will fill it in'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('resume-ai-consent-dialog')), findsNothing);
  });

  testWidgets('agreeing allows the AI to read the resume', (tester) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await askResumeAiConsent(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resume-ai-consent-allow')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });
}
