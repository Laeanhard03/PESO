// TEMPORARY visual-QA helper: Facebook Job Importer.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Admin/facebook_job_importer_section.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

Map<String, dynamic> _r(String id, String status, Map<String, dynamic> f,
        [List<Map<String, dynamic>> d = const []]) =>
    {
      'id': id,
      'sourceUrl': 'https://www.facebook.com/PESOMontalban/posts/pfbid0abc$id',
      'status': status,
      'extractedBy': 'gemini',
      'fields': {'category': 'walk_in_application', ...f},
      'duplicates': d,
      'createdAt': '2026-12-06T02:00:00.000Z',
    };

class _Api implements FacebookImportApi {
  @override
  Future<Map<String, dynamic>> list({String? search, String? status, String? from, String? to}) async =>
      {
        'imports': status == 'draft'
            ? [
                _r('a2', 'draft', {
                  'title': 'Cashier',
                  'company': 'Jollibee Rodriguez',
                  'description': 'Handles payments and receipts.',
                  'qualifications': ['At least 18 years old', 'Senior high school graduate'],
                  'contact': 'PESO Montalban, Municipal Hall',
                }, [
                  {'type': 'same_position_company', 'where': 'job', 'title': 'Cashier', 'company': 'Jollibee Rodriguez'}
                ]),
              ]
            : [
                _r('h1', 'approved', {'title': 'Welder', 'company': 'Steelworks Inc.'}),
                _r('h2', 'rejected', {'title': 'Cook', 'company': 'Max\'s'}),
                _r('h3', 'archived', {'title': 'Driver', 'company': 'LBC'}),
              ]
      };
  @override
  Future<Map<String, dynamic>> checkLink(String url) async => {};
  @override
  Future<Map<String, dynamic>> create({required String sourceUrl, String pageName = '', String postText = '', List<FacebookPoster> posters = const [], bool manual = false, bool recropLogo = false}) async => {};
  @override
  Future<Map<String, dynamic>> update(String id, Map<String, dynamic> fields) async => {};
  @override
  Future<Map<String, dynamic>> approve(String id, {Map<String, dynamic>? fields, bool confirmDuplicate = false, bool? useLogo, String? logoId}) async => {};
  @override
  Future<Map<String, dynamic>> setLogo(String id, {required String action, FacebookPoster? image}) async => {};
  @override
  Future<Map<String, dynamic>> reject(String id, {String reason = ''}) async => {};
  @override
  Future<Map<String, dynamic>> archive(String id) async => {};
}

void main() {
  setUpAll(base.loadFonts);
  final sizes = {'desktop': const Size(1280, 2900), 'mobile': const Size(390, 4600)};
  for (final size in sizes.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final name = 'fb_${size.key}_${mode.name}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: PesoTheme.light,
            darkTheme: PesoTheme.dark,
            themeMode: mode,
            home: Scaffold(body: FacebookJobImporterSection(api: _Api())),
          ),
        ));
        await tester.pumpAndSettle();
        await base.shot(tester, key, name);
      });
    }
  }
}
