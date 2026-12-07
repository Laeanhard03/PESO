import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_models/peso_desk.dart';
import 'package:peso_prototype/peso_services/app_toast.dart';
import 'package:peso_prototype/peso_ui/Admin/peso_desk_section.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_job_feed_tab.dart';

class _FakeDeskApi implements PesoDeskApi {
  PesoDeskInfo stored = PesoDeskInfo.fallback;
  PesoDeskInfo? lastSaved;

  @override
  Future<PesoDeskInfo> load() async => stored;

  @override
  Future<PesoDeskInfo> save(PesoDeskInfo desk) async {
    lastSaved = desk;
    return stored = desk;
  }
}

void main() {
  tearDown(() {
    AppToast.dismiss();
    PesoDeskStore.current.value = PesoDeskInfo.fallback;
  });

  group('desk details', () {
    test('format the days and hours job seekers read', () {
      expect(PesoDeskInfo.fallback.hoursLabel, 'Mon–Fri, 8:00 AM–5:00 PM');
      expect(
        PesoDeskInfo.fallback
            .copyWith(days: [1, 3, 5], opensAt: '13:30', closesAt: '16:00')
            .hoursLabel,
        'Mon, Wed, Fri, 1:30 PM–4:00 PM',
      );
      expect(
        PesoDeskInfo.fallback.copyWith(days: [1, 2, 6]).daysLabel,
        'Mon, Tue, Sat',
      );
    });

    test('open status follows Philippine time, or the admin override', () {
      const desk = PesoDeskInfo.fallback;
      // Mon 7 Dec 2026, 09:00 in Manila = 01:00 UTC.
      expect(desk.isOpenAt(DateTime.utc(2026, 12, 7, 1)), isTrue);
      // 17:30 in Manila is after closing.
      expect(desk.isOpenAt(DateTime.utc(2026, 12, 7, 9, 30)), isFalse);
      // Sunday.
      expect(desk.isOpenAt(DateTime.utc(2026, 12, 6, 1)), isFalse);
      expect(
        desk.copyWith(mode: 'closed').isOpenAt(DateTime.utc(2026, 12, 7, 1)),
        isFalse,
      );
      expect(
        desk.copyWith(mode: 'open').isOpenAt(DateTime.utc(2026, 12, 6, 1)),
        isTrue,
      );
    });

    test('bad saved data falls back to safe values', () {
      final desk = PesoDeskInfo.fromJson({
        'name': '',
        'days': [0, 9],
        'opensAt': '8am',
        'mode': 'maybe',
      });
      expect(desk, PesoDeskInfo.fallback);
    });
  });

  testWidgets('admins edit the desk and job seekers see it in the Job Feed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _FakeDeskApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: PesoTheme.light,
        home: Scaffold(body: PesoDeskSection(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('desk-save'));
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.descendant(
              of: save,
              matching: find.byWidgetPredicate(
                (widget) => widget is ButtonStyleButton,
              ),
            ),
          )
          .onPressed,
      isNull,
      reason: 'nothing to save before a change',
    );

    await tester.enterText(
      find.byKey(const ValueKey('desk-location')),
      'Ground Flr, New Municipal Hall',
    );
    await tester.tap(find.byKey(const ValueKey('desk-day-6')));
    await tester.enterText(
      find.byKey(const ValueKey('desk-notice')),
      'Closed on Dec 8 for the holiday',
    );
    await tester.tap(find.text('Closed now'));
    await tester.pumpAndSettle();
    expect(find.text('Not saved yet.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('desk-preview')),
        matching: find.text('Closed'),
      ),
      findsOneWidget,
    );

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.lastSaved!.location, 'Ground Flr, New Municipal Hall');
    expect(api.lastSaved!.days, [1, 2, 3, 4, 5, 6]);
    expect(api.lastSaved!.mode, 'closed');
    expect(find.text('This is what job seekers see now.'), findsOneWidget);
    expect(PesoDeskStore.current.value, api.lastSaved);

    // The job seeker's Job Feed shows the saved details.
    await tester.pumpWidget(
      MaterialApp(
        theme: PesoTheme.light,
        home: Scaffold(
          body: UserJobFeedTab(
            userName: 'Test applicant',
            availableJobs: const [],
            selectedJob: null,
            onSelectJob: (_) {},
            onEvaluateJob: (_) {},
            translate: (text) => text,
            primary: const Color(0xFF006D37),
            textDark: const Color(0xFF17352B),
            textLight: const Color(0xFF52675D),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final card = find.byKey(const ValueKey('peso-desk-card'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.text(
          'Ground Flr, New Municipal Hall · Mon–Sat, 8:00 AM–5:00 PM',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.text('Closed on Dec 8 for the holiday'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Closed')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid hours are explained before saving', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _FakeDeskApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PesoDeskSection(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    for (var day = 1; day <= 5; day++) {
      final chip = find.byKey(ValueKey('desk-day-$day'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
    }
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('desk-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Choose at least one open day.'), findsOneWidget);
    expect(api.lastSaved, isNull);
    expect(tester.takeException(), isNull);
  });
}
