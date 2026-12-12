import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_events_calendar.dart';

void main() {
  testWidgets('Calendar navigates months and reveals event details by date', (
    tester,
  ) async {
    final today = DateTime.now();
    final eventDay = today.day == 1 ? 2 : 1;
    final eventDate = DateTime(today.year, today.month, eventDay);
    final dateKey =
        '${eventDate.year.toString().padLeft(4, '0')}-'
        '${eventDate.month.toString().padLeft(2, '0')}-'
        '${eventDate.day.toString().padLeft(2, '0')}';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PesoEventsCalendar(
              initialDate: today,
              events: [
                {
                  'id': 'job-fair',
                  'title': 'Community Job Fair',
                  'date': dateKey,
                  'time': '8:00 AM - 5:00 PM',
                  'venue': 'Municipal Covered Court',
                  'description': 'Bring an updated resume.',
                },
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('No events scheduled for'), findsOneWidget);
    await tester.tap(find.byKey(Key('peso-calendar-day-$dateKey')));
    await tester.pumpAndSettle();
    expect(find.text('Community Job Fair'), findsOneWidget);
    expect(find.textContaining('Municipal Covered Court'), findsOneWidget);
    expect(find.text('Bring an updated resume.'), findsOneWidget);

    final nextMonth = DateTime(today.year, today.month + 1);
    await tester.tap(find.byKey(const Key('peso-calendar-next-month')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '${_monthName(nextMonth.month).substring(0, 3)} ${nextMonth.year}',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('No events scheduled for'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Calendar adapts to phone and tablet widths without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget calendarPage() => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PesoEventsCalendar(
            events: const [
              {
                'id': 'long-event',
                'title': 'A Community Employment and Career Opportunity Fair',
                'date': '2026-12-04',
                'time': '8:00 AM - 5:00 PM',
                'venue': 'Montalban Municipal Covered Court',
                'description': 'Bring an updated resume and valid identification.',
              },
            ],
            initialDate: DateTime(2026, 12, 4),
          ),
        ),
      ),
    );

    await tester.pumpWidget(calendarPage());
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const Key('peso-calendar-next-month'))).right,
        lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpWidget(calendarPage());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

String _monthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
