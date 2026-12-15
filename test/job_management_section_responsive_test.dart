import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/job_management_section.dart';

const MethodChannel _secureStorageChannel = MethodChannel(
  'plugins.it_nomads.com/flutter_secure_storage',
);

void main() {
  test(
    'job image uploads reject sharing links and job cards use bounded layouts',
    () {
      final source = File('lib/peso_ui/Admin/job_management_section.dart')
          .readAsStringSync();
      final api = File('lib/peso_services/peso_api_client.dart')
          .readAsStringSync();
      final model = File('backend/src/job_postings.js').readAsStringSync();

      expect(source, contains('FileType.image'));
      expect(source, contains('withData: true'));
      expect(source, contains('adminUploadJobImage'));
      expect(source, contains('JPG, PNG, or WEBP'));
      expect(source, contains('photos.app.goo.gl'));
      expect(source, contains('photos.google.com'));
      expect(source, contains('width: cardWidth'));
      expect(source, contains('constraints.maxWidth >= 900'));
      expect(source, contains('maxLines: compact ? 3 : 4'));
      expect(source, contains('TextOverflow.ellipsis'));
      expect(api, contains("'/api/admin/job-images'"));
      expect(model, contains('photos.app.goo.gl'));
      expect(model, contains('photos.google.com'));
    },
  );

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          _secureStorageChannel,
          (MethodCall methodCall) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, null);
  });

  for (final size in <Size>[
    const Size(360, 800),
    const Size(768, 1024),
    const Size(1366, 900),
  ]) {
    testWidgets('Job posting screen fits each responsive viewport', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: JobManagementSection())),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Job Postings'), findsOneWidget);
      expect(find.text('Walk-in Application'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Local Recruitment Activity (LRA)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
