import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/theme_preferences.dart';

void main() {
  testWidgets('theme choice is offered again after a saved choice', (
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

    await ThemePreferences.save(ThemeMode.light);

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

    await tester.tap(find.text('Open theme prompt'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-choice-prompt')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme-choice-light')));
    await tester.pumpAndSettle();
    expect(PesoTheme.themeMode.value, ThemeMode.light);

    await ThemePreferences.save(ThemeMode.system);
  });
}
