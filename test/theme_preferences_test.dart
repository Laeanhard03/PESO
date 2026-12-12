import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/theme_preferences.dart';

void main() {
  testWidgets('theme choice is asked once and skipped on later page loads', (
    tester,
  ) async {
    const storageChannel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final storage = <String, String>{};
    messenger.setMockMethodCallHandler(storageChannel, (call) async {
      final arguments = Map<Object?, Object?>.from(call.arguments as Map);
      final key = arguments['key'] as String;
      if (call.method == 'write') {
        storage[key] = arguments['value'] as String;
        return null;
      }
      if (call.method == 'read') return storage[key];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(storageChannel, null));

    await ThemePreferences.restore();

    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              pageContext = context;
              return FilledButton(
                onPressed: () => ThemeChoicePrompt.showOnPageLoad(pageContext),
                child: const Text('Open theme prompt'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open theme prompt'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-choice-prompt')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-choice-dark')));
    await tester.pumpAndSettle();
    expect(PesoTheme.themeMode.value, ThemeMode.dark);
    expect(storage['peso.theme-mode.v1'], 'dark');

    // Simulate startup on a later website visit: the choice is read from
    // persistent storage before the landing page decides whether to prompt.
    await ThemePreferences.restore();
    await tester.tap(find.text('Open theme prompt'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-choice-prompt')), findsNothing);
    expect(PesoTheme.themeMode.value, ThemeMode.dark);
  });
}
