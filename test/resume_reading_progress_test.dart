import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/resume_ai_autofill.dart';

void main() {
  testWidgets(
    'reading progress bar moves, counts seconds and fills when done',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final finished = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReadingResumeProgressDialog(finished: finished)),
        ),
      );
      double bar() => tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('resume-reading-bar')),
          )
          .value!;
      await tester.pump(const Duration(milliseconds: 300));
      final early = bar();
      expect(
        find.text('Connecting to the PESO JobKonek server for resume reading…'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(bar(), greaterThan(early));
      expect(bar(), lessThan(1));
      expect(
        find.textContaining('ChatGPT is reading your document pages and preparing profile details'),
        findsOneWidget,
      );
      expect(find.textContaining('Gemini'), findsNothing);
      finished.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(bar(), 1.0);
      expect(find.textContaining('Done!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
