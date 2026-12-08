import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_models.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_notification_bell.dart';
import 'package:peso_prototype/peso_ui/User/user_concerns_panel.dart';

void main() {
  testWidgets('job seeker sends a concern from Settings and sees the PESO reply', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = <Map<String, dynamic>>[
      {
        'id': 'c1', 'topicLabel': 'My account', 'message': 'Hindi ako maka-login kahapon.',
        'status': 'resolved', 'reply': 'Naayos na po.', 'createdAt': '2026-12-01T01:00:00Z',
      },
    ];
    Map<String, dynamic>? sent;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: UserConcernsPanel(
            loader: () async => List.of(store),
            sender: ({required topic, required message, jobTitle = ''}) async {
              sent = {'topic': topic, 'message': message, 'jobTitle': jobTitle};
              store.insert(0, {
                'id': 'c2', 'topicLabel': kConcernTopics[topic], 'message': message,
                'status': 'open', 'reply': '', 'createdAt': '2026-12-08T01:00:00Z',
              });
              return {'ok': true};
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('PESO reply: Naayos na po.'), findsOneWidget);
    expect(find.text('Resolved'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-send-concern')));
    await tester.pumpAndSettle();
    // Validation: topic and message are required.
    await tester.tap(find.byKey(const Key('concern-submit')));
    await tester.pump();
    expect(find.byKey(const Key('concern-error')), findsOneWidget);
    expect(sent, isNull);

    await tester.tap(find.byKey(const Key('concern-topic')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No job match / job suggestions').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('concern-job')), 'Office Clerk');
    await tester.enterText(find.byKey(const Key('concern-message')), 'Wala pa po akong job match.');
    await tester.tap(find.byKey(const Key('concern-submit')));
    await tester.pumpAndSettle();
    expect(sent, {'topic': 'job_match', 'message': 'Wala pa po akong job match.', 'jobTitle': 'Office Clerk'});
    expect(find.text('Waiting for PESO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('admin concern parses from the API', () {
    final c = Concern.fromJson({
      'id': 'abc', 'applicantName': 'Juan Dela Cruz', 'barangay': 'San Jose',
      'jobTitle': 'Clerk', 'message': 'Help', 'status': 'resolved', 'reply': 'Done',
      'topicLabel': 'Other', 'createdAt': '2026-12-08T00:00:00Z',
    });
    expect(c.id, 'abc');
    expect(c.resolved, isTrue);
    expect(c.reply, 'Done');
    expect(c.targetJob, 'Clerk');
  });

  testWidgets('admin deletes one notification and clears all read ones', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rows = <Map<String, dynamic>>[
      {'id': 'n1', 'kind': 'registration', 'title': 'New registration', 'message': 'A', 'read': false, 'createdAt': '2026-12-08T00:00:00Z'},
      {'id': 'n2', 'kind': 'concern', 'title': 'New concern', 'message': 'B', 'read': true, 'createdAt': '2026-12-08T00:00:00Z'},
      {'id': 'n3', 'kind': 'application', 'title': 'New application', 'message': 'C', 'read': true, 'createdAt': '2026-12-08T00:00:00Z'},
    ];
    final deleteCalls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(actions: [
          AdminNotificationBell(
            refreshEvery: const Duration(hours: 1),
            loader: () async => {'notifications': List.of(rows), 'unreadCount': rows.where((r) => r['read'] != true).length},
            marker: ({ids = const [], all = false}) async => {'unreadCount': 0},
            deleter: ({ids = const [], allRead = false}) async {
              deleteCalls.add(allRead ? 'allRead' : ids.join(','));
              rows.removeWhere((r) => allRead ? r['read'] == true : ids.contains(r['id']));
              return {'unreadCount': rows.where((r) => r['read'] != true).length};
            },
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-notification-bell')));
    await tester.pumpAndSettle();
    expect(find.text('New concern'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('admin-notification-delete-n1')));
    await tester.pumpAndSettle();
    expect(find.text('New registration'), findsNothing);
    await tester.tap(find.byKey(const Key('admin-notifications-clear-read')));
    await tester.pumpAndSettle();
    expect(deleteCalls, ['n1', 'allRead']);
    expect(find.text('New concern'), findsNothing);
    expect(find.text('No notifications yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
