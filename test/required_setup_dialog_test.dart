import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_loading_line.dart';
import 'package:peso_prototype/peso_ui/User/required_setup_dialog.dart';

void main() {
  Future<String?> open(
    WidgetTester tester,
    String step, {
    Future<void> Function()? act,
  }) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? result = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<String>(
                context: context,
                barrierDismissible: false,
                builder: (_) => RequiredSetupDialog(
                  step: step,
                  resumeDone: step == 'nsrp',
                  nsrpDone: false,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act?.call();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('privacy step needs the checkbox and has no Cancel', (
    tester,
  ) async {
    final result = await open(
      tester,
      'consent',
      act: () async {
        expect(find.text('Cancel'), findsNothing);
        final agree = find.byKey(const Key('required-setup-consent'));
        expect(tester.widget<FilledButton>(agree).onPressed, isNull);
        await tester.ensureVisible(find.byKey(const Key('required-setup-agree')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('required-setup-agree')));
        await tester.pump();
        await tester.tap(agree);
      },
    );
    expect(result, 'consent');
  });

  testWidgets('back button cannot close the resume step', (tester) async {
    await open(
      tester,
      'resume',
      act: () async {
        await tester.binding.handlePopRoute();
      },
    );
    expect(find.byKey(const Key('required-setup-dialog')), findsOneWidget);
    expect(find.byKey(const Key('required-setup-build')), findsOneWidget);
    expect(find.byKey(const Key('required-setup-upload')), findsOneWidget);
  });

  testWidgets('the only way out is Log out', (tester) async {
    final result = await open(
      tester,
      'nsrp',
      act: () => tester.tap(find.byKey(const Key('required-setup-logout'))),
    );
    expect(result, 'logout');
  });

  testWidgets('loading line shows and closes', (tester) async {
    late PesoLoadingLine loading;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                loading = PesoLoadingLine.show(context, title: 'Saving…'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.byKey(const Key('peso-loading-line')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    loading.close();
    loading.close();
    await tester.pump();
    expect(find.byKey(const Key('peso-loading-line')), findsNothing);
  });

  testWidgets('loading line updates progress and dismisses once', (tester) async {
    late PesoLoadingLine loading;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      TextButton(onPressed: () {
        taps++;
        loading = PesoLoadingLine.show(context, title: 'Updating your profile',
          message: 'Reading your resume');
      }, child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.text('Reading your resume'), findsOneWidget);
    loading.updateMessage('Updating your profile and job matches');
    await tester.pump();
    expect(find.text('Updating your profile and job matches'), findsOneWidget);
    expect(find.text('Reading your resume'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(taps, 1);
    loading.close();
    loading.updateMessage('Ignored');
    loading.close();
    await tester.pump();
    expect(find.byKey(const Key('peso-loading-line')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading line closed before its first frame never gets stuck', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      TextButton(onPressed: () {
        final loading = PesoLoadingLine.show(context, title: 'Fast operation');
        loading.close();
        loading.close();
      }, child: const Text('fast')))));
    await tester.tap(find.text('fast'));
    await tester.pump();
    expect(find.byKey(const Key('peso-loading-line')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
