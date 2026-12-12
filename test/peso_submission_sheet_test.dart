import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_services/peso_api_client.dart';
import 'package:peso_prototype/peso_ui/User/peso_submission_sheet.dart';

Map<String, dynamic> _ready({
  String status = 'not_sent',
  List<Map<String, dynamic>> problems = const [],
}) => {
  'ok': true,
  'submission': {'status': status, 'sentAt': null},
  'ready': problems.isEmpty,
  'problems': problems,
  'configured': true,
  'preview': {
    'from': 'Juan Cruz via JobKonek <sender@example.test>',
    'replyTo': 'juan@example.test',
    'to': 'PESO Montalban <peso@example.test>',
    'subject': 'Job Application – Juan Cruz – Office Clerk',
    'text': 'Good day, PESO Montalban,\n\nMatch Percentage: 73%',
  },
  'attachments': problems.isEmpty
      ? [
          {'kind': 'resume', 'label': 'Resume', 'fileName': 'Juan_Cruz_Resume.pdf', 'artifactId': 'a1'},
          {'kind': 'nsrp', 'label': 'PESO Form', 'fileName': 'Juan_Cruz_PESO_Form.pdf', 'artifactId': 'a2'},
        ]
      : const [],
};

const _application = {'id': 'app1', 'jobTitle': 'Office Clerk'};

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _host(void Function(BuildContext) open) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(onPressed: () => open(context), child: const Text('open')),
      ),
    ),
  ),
);

void main() {
  testWidgets('status row shows each state and its button', (tester) async {
    for (final entry in {
      'not_sent': 'Send Application to PESO',
      'failed': 'Try again',
      'sent': 'View sent email',
    }.entries) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PesoSubmissionRow(
            application: {
              'id': 'x',
              'pesoSubmission': {'status': entry.key, 'sentAt': '2026-12-08T02:00:00Z'},
            },
            onOpen: () {},
          ),
        ),
      ));
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text(pesoSubmissionLabel(entry.key)), findsOneWidget);
    }
    expect(pesoSubmissionStatusOf(const {}), 'not_sent');
  });

  testWidgets('preview then Confirm and Send sends once and shows Sent', (tester) async {
    await _phone(tester);
    var sends = 0;
    bool? changed;
    await tester.pumpWidget(_host((context) async {
      changed = await showPesoSubmissionSheet(
        context,
        application: _application,
        loader: (_) async => _ready(),
        sender: (_) async {
          sends++;
          return {'ok': true, 'submission': {'status': 'sent', 'sentAt': '2026-12-08T02:00:00Z'}};
        },
      );
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Juan_Cruz_Resume.pdf'), findsOneWidget);
    expect(find.text('Juan_Cruz_PESO_Form.pdf'), findsOneWidget);
    expect(find.textContaining('Job Application – Juan Cruz – Office Clerk'), findsOneWidget);
    expect(find.textContaining('Reply-To'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('peso-send-confirm')));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(find.byKey(const Key('peso-send-sent-note')), findsOneWidget);
    expect(find.byKey(const Key('peso-send-confirm')), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
  });

  testWidgets('missing documents keep Send off and link to the editor', (tester) async {
    await _phone(tester);
    var openedResume = 0;
    await tester.pumpWidget(_host((context) => showPesoSubmissionSheet(
      context,
      application: _application,
      onFixResume: () => openedResume++,
      loader: (_) async => _ready(problems: [
        {'kind': 'resume', 'target': 'resume', 'code': 'resume_missing',
         'message': 'You have no saved Resume yet. Finish and save your Resume first.'},
      ]),
      sender: (_) async => throw StateError('must not send'),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final button = tester.widget<ButtonStyleButton>(find.byKey(const Key('peso-send-confirm')));
    expect(button.onPressed, isNull);
    expect(find.textContaining('no saved Resume'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peso-send-fix-resume_missing')));
    await tester.pumpAndSettle();
    expect(openedResume, 1);
  });

  testWidgets('a failed send shows the reason and allows a retry', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(_host((context) => showPesoSubmissionSheet(
      context,
      application: _application,
      loader: (_) async => _ready(),
      sender: (_) async => throw const PesoApiException(
        statusCode: 502,
        code: 'email_connection_failed',
        message: 'The email server could not be reached. Check your connection and try again.',
        details: {'submission': {'status': 'failed'}},
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('peso-send-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('peso-send-error')), findsOneWidget);
    expect(find.text('Try again: Confirm and Send'), findsOneWidget);
    final button = tester.widget<ButtonStyleButton>(find.byKey(const Key('peso-send-confirm')));
    expect(button.onPressed, isNotNull);
  });
}
