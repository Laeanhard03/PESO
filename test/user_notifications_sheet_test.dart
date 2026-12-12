import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/User/user_notifications_sheet.dart';

void main() {
  testWidgets('new and earlier groups, icons, mark all and open', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? opened;
    var markedAll = false;
    final now = DateTime.now().toUtc();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UserNotificationsSheet(
          notifications: [
            {'id': 'peso:1', 'kind': 'peso_submission', 'status': 'sent', 'tone': 'success',
             'title': 'Sent to PESO Montalban', 'message': 'Your Resume and PESO Form for Office Clerk were emailed to PESO.',
             'applicationId': '1', 'createdAt': now.toIso8601String(), 'read': false},
            {'id': 'application:1', 'kind': 'application', 'status': 'submitted', 'tone': 'info',
             'title': 'Application saved', 'message': 'Office Clerk — ABC', 'applicationId': '1',
             'createdAt': now.subtract(const Duration(days: 2)).toIso8601String(), 'read': true},
          ],
          onOpen: (item) => opened = item,
          onMarkAllRead: () => markedAll = true,
          onViewAll: () {},
        ),
      ),
    ));
    expect(find.text('1 new'), findsOneWidget);
    expect(find.text('NEW'), findsOneWidget);
    expect(find.text('EARLIER'), findsOneWidget);
    expect(find.text('Just now'), findsOneWidget);
    expect(find.text('2 days ago'), findsOneWidget);
    await tester.tap(find.byKey(const Key('user-notifications-mark-all')));
    expect(markedAll, isTrue);
    await tester.tap(find.byKey(const ValueKey('user-notification-peso:1')));
    expect(opened?['kind'], 'peso_submission');
    expect(tester.takeException(), isNull);
  });
}
