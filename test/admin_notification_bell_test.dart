import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_notification_bell.dart';

void main() {
  testWidgets('bell shows unread count, lists, marks read and opens the record', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var unread = 2;
    final marked = <String>[];
    Map<String, dynamic>? opened;
    final now = DateTime.now().toUtc();
    final items = [
      {'id': 'n1', 'kind': 'registration', 'title': 'New job seeker registered',
       'message': 'Maria Santos created a JobKonek account.', 'createdAt': now.toIso8601String(), 'read': false},
      {'id': 'n2', 'kind': 'application', 'title': 'New job application',
       'message': 'Juan applied for Office Clerk.', 'createdAt': now.subtract(const Duration(hours: 3)).toIso8601String(), 'read': false},
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(actions: [
          AdminNotificationBell(
            loader: () async => {'notifications': items, 'unreadCount': unread},
            marker: ({List<String> ids = const [], bool all = false}) async {
              marked.addAll(all ? ['all'] : ids);
              unread = all ? 0 : unread - ids.length;
              return {'unreadCount': unread};
            },
            onOpen: (item) => opened = item,
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin-notification-count')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin-notification-bell')));
    await tester.pumpAndSettle();
    expect(find.text('Notifications (2 new)'), findsOneWidget);
    expect(find.textContaining('Maria Santos'), findsOneWidget);
    expect(find.textContaining('3 h ago'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin-notification-n1')));
    await tester.pumpAndSettle();
    expect(marked, ['n1']);
    expect(opened?['kind'], 'registration');
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('age labels', () {
    final now = DateTime(2026, 12, 8, 12);
    expect(adminNotificationAge(now.subtract(const Duration(seconds: 20)).toIso8601String(), now: now), 'Just now');
    expect(adminNotificationAge(now.subtract(const Duration(minutes: 5)).toIso8601String(), now: now), '5 min ago');
    expect(adminNotificationAge(now.subtract(const Duration(days: 2)).toIso8601String(), now: now), '2 days ago');
  });
}
