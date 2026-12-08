import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_models.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_ui.dart';

Applicant _a(int id, String name, String status) => Applicant(
  uid: 'u$id', id: id, name: name, barangay: 'San Jose', targetJob: 'Clerk',
  registeredDate: DateTime(2026, 12, id), yearsExperience: 1,
  resumeSubmitted: true, formSubmitted: true, matchStatus: status,
  matchedJobsCount: status == 'matched' ? 2 : 0, resumeFileName: 'r.pdf',
);

void main() {
  testWidgets('tapping a dashboard card filters the applicant table', (tester) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ApplicantAnalyticsSection(applicants: [
          _a(1, 'Ana Matched', 'matched'),
          _a(2, 'Ben Low', 'not_matched'),
          _a(3, 'Cara Pending', 'pending'),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ben Low'), findsOneWidget);
    expect(find.text('Cara Pending'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dashboard-kpi-matched')));
    await tester.pumpAndSettle();
    expect(find.text('Ana Matched'), findsOneWidget);
    expect(find.text('Ben Low'), findsNothing);
    expect(find.text('Showing: Matched to a job (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dashboard-kpi-low')));
    await tester.pumpAndSettle();
    expect(find.text('Ben Low'), findsOneWidget);
    expect(find.text('Ana Matched'), findsNothing);

    await tester.tap(find.byKey(const Key('dashboard-kpi-reviewed')));
    await tester.pumpAndSettle();
    expect(find.text('Ana Matched'), findsOneWidget);
    expect(find.text('Ben Low'), findsOneWidget);
    expect(find.text('Cara Pending'), findsNothing);

    await tester.tap(find.byKey(const Key('dashboard-status-filter-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Cara Pending'), findsOneWidget);
    expect(find.byKey(const Key('dashboard-status-filter-label')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
