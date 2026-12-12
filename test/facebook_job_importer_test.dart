import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_services/app_toast.dart';
import 'package:peso_prototype/peso_services/peso_api_client.dart';
import 'package:peso_prototype/peso_ui/Admin/admin_models.dart';
import 'package:peso_prototype/peso_ui/Admin/facebook_job_importer_section.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/facebook_source_badge.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_employer_branding.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_vacancies_tab.dart';

const _link = 'https://www.facebook.com/PESOMontalban/posts/pfbid0abc';
// A real 1 × 1 PNG, so logo previews decode in tests.
const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

Map<String, dynamic> _record(
  String id, {
  String status = 'draft',
  Map<String, dynamic> fields = const {},
  List<Map<String, dynamic>> duplicates = const [],
  Map<String, dynamic>? logo,
}) => {
  'logo': ?logo,
  'id': id,
  'sourceUrl': _link,
  'pageName': 'PESO Montalban',
  'status': status,
  'extractedBy': 'gemini',
  'fields': {'category': 'walk_in_application', ...fields},
  'duplicates': duplicates,
  'createdAt': '2026-12-06T02:00:00.000Z',
};

class _FakeApi implements FacebookImportApi {
  final calls = <String>[];
  final created = <Map<String, dynamic>>[];
  Map<String, dynamic>? lastCreate;
  Map<String, dynamic>? lastApproveFields;
  Map<String, dynamic>? lastApproveLogo;
  final logoCalls = <String>[];
  FacebookPoster? lastLogoImage;
  bool duplicateOnFirstApprove = false;
  List<Map<String, dynamic>> drafts = [];
  List<Map<String, dynamic>> history = [];

  @override
  Future<Map<String, dynamic>> list({
    String? search,
    String? status,
    String? from,
    String? to,
  }) async {
    calls.add('list:${status ?? ''}:${search ?? ''}');
    return {'imports': status == 'draft' ? drafts : history};
  }

  @override
  Future<Map<String, dynamic>> checkLink(String url) async {
    calls.add('check');
    return {'sourceUrl': url, 'duplicates': <Map<String, dynamic>>[]};
  }

  @override
  Future<Map<String, dynamic>> create({
    required String sourceUrl,
    String pageName = '',
    String postText = '',
    List<FacebookPoster> posters = const [],
    bool manual = false,
    bool recropLogo = false,
  }) async {
    lastCreate = {
      'sourceUrl': sourceUrl,
      'postText': postText,
      'posters': posters,
      'manual': manual,
      'recropLogo': recropLogo,
    };
    return {
      'imports': [
        _record(
          'a1',
          fields: {
            'title': 'Service Crew',
            'company': 'Jollibee Rodriguez',
            'location': 'Rodriguez, Rizal',
            'vacancies': 5,
            'employmentType': 'Full-time',
            'description': 'Serve customers.',
            'qualifications': ['18 years old and above'],
          },
        ),
        _record(
          'a2',
          fields: {'title': 'Cashier', 'company': 'Jollibee Rodriguez'},
          duplicates: [
            {
              'type': 'same_position_company',
              'where': 'job',
              'title': 'Cashier',
              'company': 'Jollibee Rodriguez',
              'status': 'active',
            },
          ],
        ),
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> update(
    String id,
    Map<String, dynamic> fields,
  ) async {
    calls.add('update:$id');
    return {'import': _record(id, fields: fields)};
  }

  @override
  Future<Map<String, dynamic>> approve(
    String id, {
    Map<String, dynamic>? fields,
    bool confirmDuplicate = false,
    bool? useLogo,
    String? logoId,
  }) async {
    calls.add('approve:$id:$confirmDuplicate');
    lastApproveFields = fields;
    lastApproveLogo = {'useLogo': useLogo, 'logoId': logoId};
    if (duplicateOnFirstApprove && !confirmDuplicate) {
      throw const PesoApiException(
        statusCode: 409,
        code: 'duplicate_warning',
        message:
            'This looks like a job that was already imported or published.',
        details: {
          'duplicates': [
            {'type': 'same_link', 'where': 'job', 'title': 'Cashier'},
          ],
        },
      );
    }
    return {
      'import': _record(id, status: 'approved', fields: fields ?? const {}),
      'jobId': 'job1',
    };
  }

  @override
  Future<Map<String, dynamic>> setLogo(
    String id, {
    required String action,
    FacebookPoster? image,
  }) async {
    logoCalls.add('$id:$action');
    lastLogoImage = image;
    final draft = drafts.firstWhere((row) => row['id'] == id);
    return {
      'import': {
        ...draft,
        'logo': action == 'remove'
            ? null
            : {'id': 'logo-new', 'source': action, 'data': _pngBase64},
      },
    };
  }

  @override
  Future<Map<String, dynamic>> reject(String id, {String reason = ''}) async {
    calls.add('reject:$id:$reason');
    return {'import': _record(id, status: 'rejected')};
  }

  @override
  Future<Map<String, dynamic>> archive(String id) async {
    calls.add('archive:$id');
    return {'import': _record(id, status: 'archived')};
  }
}

Future<void> _pump(
  WidgetTester tester,
  _FakeApi api, {
  Size size = const Size(1280, 2400),
  ThemeMode mode = ThemeMode.light,
  FacebookPosterPicker? picker,
  FacebookImageListener? listener,
  FacebookClipboardReader? clipboard,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: PesoTheme.light,
      darkTheme: PesoTheme.dark,
      themeMode: mode,
      home: Scaffold(
        body: FacebookJobImporterSection(
          api: api,
          pickPoster: picker,
          listenForImages: listener,
          readClipboard: clipboard,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(AppToast.dismiss);

  test('Facebook Job Importer has its own admin sidebar item', () {
    final item = kNavItems.firstWhere(
      (item) => item.tab == AdminTab.facebookImporter,
    );
    expect(item.label, 'Facebook Job Importer');
  });

  test('post links must be public Facebook post links', () {
    expect(facebookPostLinkProblem(_link), isNull);
    expect(facebookPostLinkProblem('https://fb.watch/abc'), isNull);
    expect(facebookPostLinkProblem(''), isNotNull);
    expect(facebookPostLinkProblem('https://example.com/post'), isNotNull);
    expect(facebookPostLinkProblem('https://www.facebook.com/'), isNotNull);
    expect(
      facebookPostLinkProblem('https://www.facebook.com/login'),
      isNotNull,
    );
    expect(facebookPostLinkProblem('www.facebook.com/x/posts/1'), isNotNull);
  });

  testWidgets('shows the intake screen and blocks invalid links', (
    tester,
  ) async {
    final api = _FakeApi();
    await _pump(tester, api);
    expect(find.text('Official Facebook Page connection'), findsOneWidget);
    expect(find.text('Not configured'), findsOneWidget);
    expect(find.text('Submit a Facebook post manually'), findsOneWidget);
    expect(find.text('Import History'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('fb-post-link')),
      'https://example.com/jobs',
    );
    await tester.tap(find.byKey(const ValueKey('fb-read-post')));
    await tester.pumpAndSettle();
    expect(
      find.text('Use a link from facebook.com or fb.watch.'),
      findsOneWidget,
    );
    expect(api.lastCreate, isNull);

    await tester.enterText(find.byKey(const ValueKey('fb-post-link')), _link);
    await tester.tap(find.byKey(const ValueKey('fb-read-post')));
    await tester.pumpAndSettle();
    expect(
      find.text('Paste the post text or upload the hiring poster first.'),
      findsOneWidget,
    );
    expect(api.lastCreate, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reading a post creates one draft per position and highlights gaps',
    (tester) async {
      final api = _FakeApi();
      final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]);
      await _pump(
        tester,
        api,
        picker: () async => [
          FacebookPoster(
            name: 'supervisor.png',
            bytes: png,
            mimeType: 'image/png',
          ),
          FacebookPoster(
            name: 'barista.png',
            bytes: png,
            mimeType: 'image/png',
          ),
        ],
      );
      await tester.enterText(find.byKey(const ValueKey('fb-post-link')), _link);
      await tester.enterText(
        find.byKey(const ValueKey('fb-post-text')),
        'WE ARE HIRING',
      );
      await tester.tap(find.byKey(const ValueKey('fb-pick-poster')));
      await tester.pumpAndSettle();
      // Several posters can be picked at once, and one can be removed.
      expect(find.text('supervisor.png'), findsOneWidget);
      expect(find.text('barista.png'), findsOneWidget);
      expect(find.text('Add another poster (2 of 5)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fb-pick-poster')));
      await tester.pumpAndSettle();
      expect(find.text('Add another poster (4 of 5)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fb-pick-poster')));
      await tester.pumpAndSettle();
      expect(find.text('Upload at most 5 posters per post.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fb-remove-poster-3')));
      await tester.tap(find.byKey(const ValueKey('fb-remove-poster-2')));
      await tester.pumpAndSettle();
      expect(find.text('Add another poster (2 of 5)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('fb-read-post')));
      await tester.pumpAndSettle();
      final sent = api.lastCreate!['posters'] as List<FacebookPoster>;
      expect(sent.map((poster) => poster.name), [
        'supervisor.png',
        'barista.png',
      ]);
      expect(sent.first.bytes, png);
      expect(api.lastCreate!['postText'], 'WE ARE HIRING');

      expect(find.byKey(const ValueKey('fb-draft-a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('fb-draft-a2')), findsOneWidget);
      expect(find.text('Drafts to review (2)'), findsOneWidget);
      // The cashier draft is missing required details and flags a duplicate.
      expect(find.text('Possible duplicate'), findsOneWidget);
      expect(find.text('Needed before approving'), findsWidgets);
      expect(
        find.text('Not found in the post. Required before approving.'),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('approve is blocked until required fields are filled', (
    tester,
  ) async {
    final api = _FakeApi()
      ..drafts = [
        _record('d1', fields: {'title': 'Cashier', 'company': 'Jollibee'}),
      ];
    await _pump(tester, api);
    final approve = find.byKey(const ValueKey('fb-approve-d1'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(
      find.text('Fill in the highlighted fields before approving.'),
      findsOneWidget,
    );
    expect(api.calls.where((call) => call.startsWith('approve')), isEmpty);

    Future<void> fill(String key, String value) async {
      final field = find.byKey(ValueKey('fb-field-d1-$key'));
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await fill('location', 'Rodriguez, Rizal');
    await fill('vacancies', '2');
    await fill('description', 'Handle payments.');
    await tester.pumpAndSettle();
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(api.calls, contains('approve:d1:false'));
    expect(api.lastApproveFields!['vacancies'], 2);
    // Salary and employment type are optional: posts often leave them out.
    expect(api.lastApproveFields!['salary'], '');
    expect(api.lastApproveFields!['employmentType'], '');
    expect(find.byKey(const ValueKey('fb-draft-d1')), findsNothing);
  });

  testWidgets('a duplicate warning asks before publishing', (tester) async {
    final api = _FakeApi()
      ..duplicateOnFirstApprove = true
      ..drafts = [
        _record(
          'd2',
          fields: {
            'title': 'Cashier',
            'company': 'Jollibee',
            'location': 'Rodriguez',
            'vacancies': 1,
            'employmentType': 'Full-time',
            'salary': '₱610/day',
            'description': 'Handle payments.',
          },
        ),
      ];
    await _pump(tester, api);
    final approve = find.byKey(const ValueKey('fb-approve-d2'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(
      find.text('Publish this job anyway?', findRichText: true),
      findsNothing,
    );
    expect(find.text('Publish anyway'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fb-confirm-action')));
    await tester.pumpAndSettle();
    expect(
      api.calls,
      containsAllInOrder(['approve:d2:false', 'approve:d2:true']),
    );
  });

  testWidgets('reject and archive ask first', (tester) async {
    final api = _FakeApi()
      ..drafts = [
        _record('r1', fields: {'title': 'Driver'}),
        _record('r2', fields: {'title': 'Helper'}),
      ];
    await _pump(tester, api);
    final reject = find.byKey(const ValueKey('fb-reject-r1'));
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('fb-reject-reason')),
      'Expired',
    );
    await tester.tap(find.byKey(const ValueKey('fb-confirm-action')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('reject:r1:Expired'));
    expect(find.byKey(const ValueKey('fb-draft-r1')), findsNothing);

    final archive = find.byKey(const ValueKey('fb-archive-r2'));
    await tester.ensureVisible(archive);
    await tester.tap(archive);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fb-confirm-action')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('archive:r2'));
    expect(find.text('No drafts waiting'), findsOneWidget);
  });

  testWidgets('history lists imports and filters by status', (tester) async {
    final api = _FakeApi()
      ..history = [
        _record('h1', status: 'approved', fields: {'title': 'Welder'}),
        _record('h2', status: 'rejected', fields: {'title': 'Cook'}),
      ];
    await _pump(tester, api);
    expect(find.byKey(const ValueKey('fb-history-row-h1')), findsOneWidget);
    expect(find.text('Welder'), findsOneWidget);
    final chip = find.byKey(const ValueKey('fb-history-status-rejected'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(api.calls.last, 'list:rejected:');
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('fits a phone screen without overflow (${mode.name})', (
      tester,
    ) async {
      final api = _FakeApi()
        ..drafts = [
          _record('m1', fields: {'title': 'Cashier'}),
        ]
        ..history = [
          _record('m2', status: 'approved', fields: {'title': 'Welder'}),
        ];
      await _pump(tester, api, size: const Size(360, 3200), mode: mode);
      expect(find.text('Official Facebook Page connection'), findsOneWidget);
      expect(find.byKey(const ValueKey('fb-history-row-m2')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('posters can be pasted (Ctrl+V) or dropped, and are checked', (
    tester,
  ) async {
    final api = _FakeApi();
    late void Function(List<FacebookPoster>) deliver;
    late void Function(bool) dragging;
    var stopped = false;
    await _pump(
      tester,
      api,
      listener: ({required onImages, required onDragging}) {
        deliver = onImages;
        dragging = onDragging;
        return () => stopped = true;
      },
    );
    expect(find.textContaining('press Ctrl+V'), findsOneWidget);

    dragging(true);
    await tester.pump();
    expect(find.text('Drop the posters to add them'), findsOneWidget);

    final png = base64Decode(_pngBase64);
    deliver([
      FacebookPoster(name: 'clip.gif', bytes: png, mimeType: 'image/gif'),
    ]);
    await tester.pump();
    expect(
      find.text('clip.gif: only JPG, PNG or WEBP images can be used.'),
      findsOneWidget,
    );
    expect(find.text('Drop the posters to add them'), findsNothing);

    deliver([
      FacebookPoster(name: 'pasted-image', bytes: png, mimeType: 'image/png'),
    ]);
    await tester.pump();
    expect(find.text('pasted-image'), findsOneWidget);
    expect(find.text('Add another poster (1 of 5)'), findsOneWidget);

    // The admin can ask for a fresh logo crop even if one is saved.
    await tester.tap(find.byKey(const ValueKey('fb-recrop-logo')));
    await tester.enterText(find.byKey(const ValueKey('fb-post-link')), _link);
    await tester.tap(find.byKey(const ValueKey('fb-read-post')));
    await tester.pumpAndSettle();
    expect((api.lastCreate!['posters'] as List).length, 1);
    expect(api.lastCreate!['recropLogo'], isTrue);

    await tester.pumpWidget(const SizedBox());
    expect(stopped, isTrue, reason: 'page listeners are removed');
  });

  testWidgets('the paste button reads a copied image from the clipboard', (
    tester,
  ) async {
    final api = _FakeApi();
    var clipboardImages = <FacebookPoster>[];
    await _pump(
      tester,
      api,
      listener: ({required onImages, required onDragging}) => () {},
      clipboard: () async => clipboardImages,
    );
    await tester.tap(find.byKey(const ValueKey('fb-paste-poster')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No image was found on the clipboard'),
      findsOneWidget,
    );
    clipboardImages = [
      FacebookPoster(
        name: 'clipboard-image',
        bytes: base64Decode(_pngBase64),
        mimeType: 'image/png',
      ),
    ];
    await tester.tap(find.byKey(const ValueKey('fb-paste-poster')));
    await tester.pumpAndSettle();
    expect(find.text('clipboard-image'), findsOneWidget);
  });

  Map<String, dynamic> completeFields() => {
    'title': 'Store Supervisor',
    'company': 'Bean & Brew Cafe',
    'location': 'Rodriguez, Rizal',
    'vacancies': 1,
    'employmentType': 'Full-time',
    'description': 'Supervise the store.',
  };

  testWidgets('a cropped logo is only used after the admin confirms it', (
    tester,
  ) async {
    final api = _FakeApi()
      ..drafts = [
        _record(
          'l1',
          fields: completeFields(),
          logo: {'id': 'logo-1', 'source': 'poster', 'data': _pngBase64},
        ),
      ];
    await _pump(tester, api);
    expect(find.byKey(const ValueKey('fb-logo-preview-l1')), findsOneWidget);
    expect(
      find.textContaining('Cropped from the poster by the AI reader'),
      findsOneWidget,
    );

    final approve = find.byKey(const ValueKey('fb-approve-l1'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Check the company logo first: choose "Use this logo" or "Remove logo".',
      ),
      findsOneWidget,
    );
    expect(api.calls.where((call) => call.startsWith('approve')), isEmpty);

    final use = find.byKey(const ValueKey('fb-logo-use-l1'));
    await tester.ensureVisible(use);
    await tester.tap(use);
    await tester.pumpAndSettle();
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(api.lastApproveLogo, {'useLogo': true, 'logoId': 'logo-1'});
  });

  testWidgets('a logo can be removed, then replaced by an upload', (
    tester,
  ) async {
    final png = base64Decode(_pngBase64);
    final api = _FakeApi()
      ..drafts = [
        _record(
          'l2',
          fields: completeFields(),
          logo: {'id': 'logo-2', 'source': 'saved', 'data': _pngBase64},
        ),
      ];
    await _pump(
      tester,
      api,
      picker: () async => [
        FacebookPoster(name: 'logo.png', bytes: png, mimeType: 'image/png'),
      ],
    );
    expect(find.textContaining('Saved logo for this company'), findsOneWidget);

    final remove = find.byKey(const ValueKey('fb-logo-remove-l2'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(api.logoCalls, ['l2:remove']);
    expect(
      find.text('No logo. Job seekers will see the company initials.'),
      findsOneWidget,
    );
    // Without a logo, approving needs no logo decision.
    final approve = find.byKey(const ValueKey('fb-approve-l2'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(api.lastApproveLogo, {'useLogo': null, 'logoId': null});
  });

  testWidgets('uploading a replacement logo counts as seen and chosen', (
    tester,
  ) async {
    final png = base64Decode(_pngBase64);
    final api = _FakeApi()..drafts = [_record('l3', fields: completeFields())];
    await _pump(
      tester,
      api,
      picker: () async => [
        FacebookPoster(name: 'logo.png', bytes: png, mimeType: 'image/png'),
      ],
    );
    final upload = find.byKey(const ValueKey('fb-logo-upload-l3'));
    await tester.ensureVisible(upload);
    await tester.tap(upload);
    await tester.pumpAndSettle();
    expect(api.logoCalls, ['l3:upload']);
    expect(api.lastLogoImage!.name, 'logo.png');
    expect(find.byKey(const ValueKey('fb-logo-preview-l3')), findsOneWidget);
    final approve = find.byKey(const ValueKey('fb-approve-l3'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(api.lastApproveLogo, {'useLogo': true, 'logoId': 'logo-new'});
  });

  test('job cards use a confirmed company logo, else the initials', () {
    expect(
      pesoJobLogoUrl({
        'companyLogoPath': '/api/public/company-logos/0123456789abcdef01234567',
      }),
      '${PesoApiClient.baseUrl}/api/public/company-logos/0123456789abcdef01234567',
    );
    expect(
      pesoJobLogoUrl({
        'logoUrl': 'https://cdn.example/logo.png',
        'companyLogoPath': '/api/public/company-logos/0123456789abcdef01234567',
      }),
      'https://cdn.example/logo.png',
    );
    expect(pesoJobLogoUrl({'companyLogoPath': 'https://evil.test/x.png'}), '');
    expect(pesoJobLogoUrl(const {'title': 'Clerk'}), '');
  });

  group('job seeker source badge', () {
    final facebookJob = <String, dynamic>{
      'id': 'j1',
      'title': 'Cashier',
      'company': 'Jollibee',
      'location': 'Rodriguez',
      'category': 'walk_in_application',
      'sourceType': 'facebook',
      'sourceUrl': _link,
    };

    test('only https Facebook links are opened', () {
      expect(facebookSourceUri(_link), isNotNull);
      expect(facebookSourceUri('http://www.facebook.com/x'), isNull);
      expect(facebookSourceUri('https://evil.test/x'), isNull);
      expect(isFacebookSourcedJob(facebookJob), isTrue);
      expect(isFacebookSourcedJob(const {'title': 'Clerk'}), isFalse);
    });

    Future<void> card(
      WidgetTester tester,
      Map<String, dynamic> job,
      Size size,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width < 520 ? 110 : 300,
                height: size.width < 520 ? 220 : null,
                child: UserVacancyCard(
                  job: job,
                  index: 0,
                  row: false,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('wide job card shows the source line', (tester) async {
      await card(tester, facebookJob, const Size(1200, 900));
      expect(find.text(FacebookSourceBadge.label), findsOneWidget);
      expect(
        find.byKey(const ValueKey('facebook-source-badge')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('small job card shows only the icon', (tester) async {
      await card(tester, facebookJob, const Size(390, 900));
      expect(find.byIcon(Icons.facebook_rounded), findsOneWidget);
      expect(find.text(FacebookSourceBadge.label), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('other jobs show no badge', (tester) async {
      await card(
        tester,
        Map<String, dynamic>.from(facebookJob)..remove('sourceType'),
        const Size(1200, 900),
      );
      expect(find.byIcon(Icons.facebook_rounded), findsNothing);
    });
  });
}
