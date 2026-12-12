import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_document_delete.dart';

void main() {
  Future<void> host(WidgetTester tester, Future<void> Function(BuildContext) onTap) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => onTap(context), child: const Text('go')),
        ),
      ),
    ));
  }

  testWidgets('cancel deletes nothing; choosing NSRP only deletes NSRP', (tester) async {
    final calls = <String>[];
    bool? result;
    await host(tester, (context) async {
      result = await confirmAndDeleteApplicantDocuments(
        context, uid: 'u1', name: 'Ana Cruz',
        deleter: (uid, kind) async {
          calls.add('$uid:$kind');
          return {'ok': true};
        },
      );
    });
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Delete documents of Ana Cruz?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(result, isFalse);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-delete-documents-nsrp')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-delete-documents-confirm')));
    await tester.pumpAndSettle();
    expect(calls, ['u1:nsrp']);
    expect(result, isTrue);
    await tester.pump(const Duration(seconds: 5));
  });
}
