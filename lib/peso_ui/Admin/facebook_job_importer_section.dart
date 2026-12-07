import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../peso_models/job_posting.dart';
import '../../peso_services/app_toast.dart';
import '../../peso_services/image_paste_drop.dart';
import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

// ---------------------------------------------------------------------------
// Data access (injectable so the screen can be tested without a server).
// ---------------------------------------------------------------------------

abstract class FacebookImportApi {
  Future<Map<String, dynamic>> list({
    String? search,
    String? status,
    String? from,
    String? to,
  });
  Future<Map<String, dynamic>> checkLink(String url);
  Future<Map<String, dynamic>> create({
    required String sourceUrl,
    String pageName,
    String postText,
    List<FacebookPoster> posters,
    bool manual,
    bool recropLogo,
  });
  Future<Map<String, dynamic>> update(String id, Map<String, dynamic> fields);
  Future<Map<String, dynamic>> approve(
    String id, {
    Map<String, dynamic>? fields,
    bool confirmDuplicate,
    bool? useLogo,
    String? logoId,
  });
  Future<Map<String, dynamic>> setLogo(
    String id, {
    required String action,
    FacebookPoster? image,
  });
  Future<Map<String, dynamic>> reject(String id, {String reason});
  Future<Map<String, dynamic>> archive(String id);
}

class PesoFacebookImportApi implements FacebookImportApi {
  const PesoFacebookImportApi();

  @override
  Future<Map<String, dynamic>> list({
    String? search,
    String? status,
    String? from,
    String? to,
  }) => PesoApiClient.adminListFacebookImports(
    search: search,
    status: status,
    from: from,
    to: to,
  );

  @override
  Future<Map<String, dynamic>> checkLink(String url) =>
      PesoApiClient.adminCheckFacebookLink(url);

  @override
  Future<Map<String, dynamic>> create({
    required String sourceUrl,
    String pageName = '',
    String postText = '',
    List<FacebookPoster> posters = const [],
    bool manual = false,
    bool recropLogo = false,
  }) => PesoApiClient.adminCreateFacebookImport(
    sourceUrl: sourceUrl,
    pageName: pageName,
    postText: postText,
    images: [
      for (final poster in posters)
        {'mimeType': poster.mimeType, 'data': base64Encode(poster.bytes)},
    ],
    manual: manual,
    recropLogo: recropLogo,
  );

  @override
  Future<Map<String, dynamic>> update(String id, Map<String, dynamic> fields) =>
      PesoApiClient.adminUpdateFacebookImport(id, fields);

  @override
  Future<Map<String, dynamic>> approve(
    String id, {
    Map<String, dynamic>? fields,
    bool confirmDuplicate = false,
    bool? useLogo,
    String? logoId,
  }) => PesoApiClient.adminApproveFacebookImport(
    id,
    fields: fields,
    confirmDuplicate: confirmDuplicate,
    useLogo: useLogo,
    logoId: logoId,
  );

  @override
  Future<Map<String, dynamic>> setLogo(
    String id, {
    required String action,
    FacebookPoster? image,
  }) => PesoApiClient.adminSetFacebookImportLogo(
    id,
    action: action,
    image: image == null
        ? null
        : {'mimeType': image.mimeType, 'data': base64Encode(image.bytes)},
  );

  @override
  Future<Map<String, dynamic>> reject(String id, {String reason = ''}) =>
      PesoApiClient.adminRejectFacebookImport(id, reason: reason);

  @override
  Future<Map<String, dynamic>> archive(String id) =>
      PesoApiClient.adminArchiveFacebookImport(id);
}

/// A poster chosen by the admin. Kept in memory only.
class FacebookPoster {
  const FacebookPoster({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String mimeType;
}

/// Returns the posters the admin picked (empty when cancelled).
typedef FacebookPosterPicker = Future<List<FacebookPoster>> Function();

/// Reads an image from the clipboard after a button press.
typedef FacebookClipboardReader = Future<List<FacebookPoster>> Function();

/// Starts listening for pasted (Ctrl+V) or dropped images; returns a stopper.
typedef FacebookImageListener = void Function() Function({
  required void Function(List<FacebookPoster> images) onImages,
  required void Function(bool dragging) onDragging,
});

FacebookPoster _posterFromPasted(PastedImage image) => FacebookPoster(
  name: image.name,
  bytes: image.bytes,
  mimeType: image.mimeType,
);

Future<List<FacebookPoster>> _readClipboardPosters() async =>
    (await readClipboardImages()).map(_posterFromPasted).toList();

void Function() _listenForPagePosters({
  required void Function(List<FacebookPoster> images) onImages,
  required void Function(bool dragging) onDragging,
}) => listenForPastedOrDroppedImages(
  onImages: (images) => onImages(images.map(_posterFromPasted).toList()),
  onDragging: onDragging,
);

const Set<String> _posterTypes = <String>{
  'image/jpeg',
  'image/png',
  'image/webp',
};

/// Problem with one image, or null when it can be sent (the server re-checks).
String? _imageProblem(FacebookPoster image) {
  final type = image.mimeType.toLowerCase().replaceFirst(
    'image/jpg',
    'image/jpeg',
  );
  if (!_posterTypes.contains(type)) {
    return '${image.name}: only JPG, PNG or WEBP images can be used.';
  }
  if (image.bytes.isEmpty || image.bytes.length > _maxPosterBytes) {
    return '${image.name}: use an image of 8 MB or less.';
  }
  return null;
}

const int _maxPosterBytes = 8 * 1024 * 1024;
const int _maxPosters = 5;
const int _maxTotalPosterBytes = 15 * 1024 * 1024;

Future<List<FacebookPoster>> _pickPostersFromDevice() async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    allowMultiple: true,
    withData: true,
  );
  if (picked == null) return const [];
  return [
    for (final file in picked.files)
      if (file.bytes != null)
        FacebookPoster(
          name: file.name,
          bytes: file.bytes!,
          mimeType: switch ((file.extension ?? '').toLowerCase()) {
            'png' => 'image/png',
            'webp' => 'image/webp',
            _ => 'image/jpeg',
          },
        ),
  ];
}

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

/// Reviewable fields, in the order the admin sees them.
const List<String> kFacebookDraftFields = <String>[
  'title',
  'company',
  'location',
  'vacancies',
  'employmentType',
  'salary',
  'description',
  'qualifications',
  'education',
  'experience',
  'skills',
  'deadline',
  'contact',
  'applicationMethod',
];

const Map<String, String> _fieldLabels = <String, String>{
  'title': 'Position',
  'company': 'Company',
  'location': 'Location',
  'vacancies': 'Number of vacancies',
  'employmentType': 'Employment type',
  'salary': 'Salary',
  'description': 'Job description',
  'qualifications': 'Qualifications (one per line)',
  'education': 'Education',
  'experience': 'Experience',
  'skills': 'Skills (one per line)',
  'deadline': 'Application deadline',
  'contact': 'Contact',
  'applicationMethod': 'How to apply',
  'recruitmentDate': 'Recruitment date (YYYY-MM-DD)',
};

/// Salary and employment type are optional: Facebook posts often leave them
/// out, and the published job then says "not stated".
const Set<String> _requiredFields = <String>{
  'title',
  'company',
  'location',
  'vacancies',
};
const Set<String> _listFields = <String>{'qualifications', 'skills'};
const Set<String> _longFields = <String>{
  'description',
  'qualifications',
  'skills',
  'applicationMethod',
};

/// A company logo waiting for the admin's review.
class FacebookImportLogo {
  const FacebookImportLogo({
    required this.id,
    required this.source,
    required this.bytes,
  });

  static FacebookImportLogo? fromJson(Object? raw) {
    if (raw is! Map || (raw['id']?.toString() ?? '').isEmpty) return null;
    Uint8List? bytes;
    try {
      final data = raw['data']?.toString() ?? '';
      bytes = data.isEmpty ? null : base64Decode(data);
    } on FormatException {
      bytes = null;
    }
    return FacebookImportLogo(
      id: raw['id'].toString(),
      source: raw['source']?.toString() ?? 'poster',
      bytes: bytes,
    );
  }

  final String id;

  /// 'poster' (cropped by the AI reader), 'saved' or 'upload'.
  final String source;
  final Uint8List? bytes;

  String get sourceLabel => switch (source) {
    'saved' => 'Saved logo for this company',
    'upload' => 'Added by an admin',
    _ => 'Cropped from the poster by the AI reader',
  };
}

class FacebookImportRecord {
  FacebookImportRecord({
    this.logo,
    required this.id,
    required this.sourceUrl,
    required this.pageName,
    required this.status,
    required this.extractedBy,
    required this.fields,
    required this.duplicates,
    required this.createdAt,
    required this.rejectReason,
  });

  factory FacebookImportRecord.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final rawDuplicates = json['duplicates'];
    return FacebookImportRecord(
      id: json['id']?.toString() ?? '',
      sourceUrl: json['sourceUrl']?.toString() ?? '',
      pageName: json['pageName']?.toString() ?? '',
      status: json['status']?.toString() ?? 'draft',
      extractedBy: json['extractedBy']?.toString() ?? 'manual',
      fields: rawFields is Map
          ? Map<String, dynamic>.from(rawFields)
          : <String, dynamic>{},
      duplicates: rawDuplicates is List
          ? rawDuplicates
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[],
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      rejectReason: json['rejectReason']?.toString() ?? '',
      logo: FacebookImportLogo.fromJson(json['logo']),
    );
  }

  final FacebookImportLogo? logo;

  final String id;
  final String sourceUrl;
  final String pageName;
  final String status;
  final String extractedBy;
  final Map<String, dynamic> fields;
  final List<Map<String, dynamic>> duplicates;
  final DateTime? createdAt;
  final String rejectReason;

  String get title {
    final value = fields['title']?.toString().trim() ?? '';
    return value.isEmpty ? 'Untitled position' : value;
  }

  String get company {
    final value = fields['company']?.toString().trim() ?? '';
    return value.isEmpty ? 'Company not stated' : value;
  }
}

// ---------------------------------------------------------------------------
// Link rules (mirrors the server, which has the final say)
// ---------------------------------------------------------------------------

const Set<String> _facebookHosts = <String>{
  'facebook.com',
  'www.facebook.com',
  'm.facebook.com',
  'web.facebook.com',
  'mbasic.facebook.com',
  'business.facebook.com',
  'fb.com',
  'www.fb.com',
  'fb.watch',
};

/// Null when the link looks like a public Facebook post, otherwise the reason.
String? facebookPostLinkProblem(String value) {
  final text = value.trim();
  if (text.isEmpty) return 'Paste the Facebook post link.';
  final uri = Uri.tryParse(text);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return 'Paste a full link that starts with https://';
  }
  if (!_facebookHosts.contains(uri.host.toLowerCase())) {
    return 'Use a link from facebook.com or fb.watch.';
  }
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (path.isEmpty ||
      RegExp(
        r'^/(login|checkpoint|home\.php|recover|signup|settings|messages)',
        caseSensitive: false,
      ).hasMatch(path)) {
    return 'Paste the link of the post itself, not a Facebook page or login screen.';
  }
  return null;
}

Future<void> _openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || facebookPostLinkProblem(url) != null) return;
  var opened = false;
  try {
    opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    AppToast.warning(
      context,
      'The post could not open. Check your browser pop-up settings and try again.',
    );
  }
}

Future<void> _copyLink(BuildContext context, String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) AppToast.success(context, 'Link copied.');
}

String _apiMessage(Object error, String fallback) =>
    error is PesoApiException ? error.message : fallback;

String _day(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

const Map<String, String> _statusLabels = <String, String>{
  'draft': 'Draft',
  'approved': 'Approved',
  'rejected': 'Rejected',
  'archived': 'Archived',
};

PesoTone _statusTone(String status) => switch (status) {
  'approved' => PesoTone.success,
  'rejected' => PesoTone.danger,
  'archived' => PesoTone.neutral,
  _ => PesoTone.warning,
};

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

/// Admin screen: import public PESO Facebook hiring posts as reviewable drafts.
/// Nothing is published until an admin approves a draft.
class FacebookJobImporterSection extends StatefulWidget {
  const FacebookJobImporterSection({
    super.key,
    this.api = const PesoFacebookImportApi(),
    this.pickPoster,
    this.readClipboard,
    this.listenForImages,
  });

  final FacebookImportApi api;
  final FacebookPosterPicker? pickPoster;

  /// Reads a copied image (defaults to the browser clipboard on web).
  final FacebookClipboardReader? readClipboard;

  /// Ctrl+V and drag and drop of images (defaults to the page on web).
  final FacebookImageListener? listenForImages;

  @override
  State<FacebookJobImporterSection> createState() =>
      _FacebookJobImporterSectionState();
}

class _FacebookJobImporterSectionState
    extends State<FacebookJobImporterSection> {
  final _pageNameController = TextEditingController(text: 'PESO Montalban');
  final _linkController = TextEditingController();
  final _postTextController = TextEditingController();
  final _linkFocus = FocusNode();
  final _searchController = TextEditingController();

  List<FacebookPoster> _posters = const [];
  bool _dragging = false;
  bool _recropLogo = false;
  void Function()? _stopListening;
  bool _reading = false;
  bool _linkTouched = false;
  String? _formError;
  bool _offerBlankDraft = false;
  List<Map<String, dynamic>> _linkDuplicates = const [];
  String _checkedLink = '';

  List<FacebookImportRecord> _drafts = [];
  bool _draftsLoading = true;
  String? _draftsError;

  List<FacebookImportRecord> _history = [];
  bool _historyLoading = true;
  String? _historyError;
  String _statusFilter = '';
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    _linkController.addListener(() => setState(() {}));
    _linkFocus.addListener(() {
      if (!_linkFocus.hasFocus) {
        setState(() => _linkTouched = true);
        _checkLinkForDuplicates();
      }
    });
    _loadDrafts();
    _loadHistory();
    final listen =
        widget.listenForImages ??
        (imagePasteDropSupported ? _listenForPagePosters : null);
    _stopListening = listen?.call(
      onImages: (images) {
        if (mounted) _addPosters(images);
      },
      onDragging: (dragging) {
        if (mounted && dragging != _dragging) {
          setState(() => _dragging = dragging);
        }
      },
    );
  }

  @override
  void dispose() {
    _stopListening?.call();
    _pageNameController.dispose();
    _linkController.dispose();
    _postTextController.dispose();
    _linkFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String? get _linkProblem => facebookPostLinkProblem(_linkController.text);
  bool get _linkValid => _linkProblem == null;

  Future<void> _checkLinkForDuplicates() async {
    final link = _linkController.text.trim();
    if (!_linkValid || link == _checkedLink) return;
    _checkedLink = link;
    try {
      final result = await widget.api.checkLink(link);
      final duplicates = result['duplicates'] is List
          ? (result['duplicates'] as List)
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];
      if (mounted && _linkController.text.trim() == link) {
        setState(() => _linkDuplicates = duplicates);
      }
    } catch (_) {
      // The full check runs again when the post is read.
    }
  }

  Future<void> _loadDrafts() async {
    setState(() {
      _draftsLoading = true;
      _draftsError = null;
    });
    try {
      final result = await widget.api.list(status: 'draft');
      if (!mounted) return;
      setState(() => _drafts = _records(result['imports']));
    } catch (error) {
      if (mounted) {
        setState(
          () => _draftsError = _apiMessage(
            error,
            'Drafts could not be loaded from the PESO API.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _draftsLoading = false);
    }
  }

  Future<void> _loadHistory() async {
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final result = await widget.api.list(
        search: _searchController.text,
        status: _statusFilter,
        from: _dateRange == null ? null : _day(_dateRange!.start),
        to: _dateRange == null ? null : _day(_dateRange!.end),
      );
      if (!mounted) return;
      setState(() => _history = _records(result['imports']));
    } catch (error) {
      if (mounted) {
        setState(
          () => _historyError = _apiMessage(
            error,
            'Import history could not be loaded from the PESO API.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  List<FacebookImportRecord> _records(Object? raw) => raw is List
      ? raw
            .whereType<Map>()
            .map(
              (row) =>
                  FacebookImportRecord.fromJson(Map<String, dynamic>.from(row)),
            )
            .toList()
      : <FacebookImportRecord>[];

  Future<void> _choosePoster() async {
    try {
      final picked = await (widget.pickPoster ?? _pickPostersFromDevice)();
      if (picked.isEmpty || !mounted) return;
      _addPosters(picked);
    } catch (_) {
      if (mounted) {
        setState(
          () => _formError = 'The image could not be opened. Try another file.',
        );
      }
    }
  }

  Future<void> _pastePosters() async {
    try {
      final pasted = await (widget.readClipboard ?? _readClipboardPosters)();
      if (!mounted) return;
      if (pasted.isEmpty) {
        setState(
          () => _formError = 'No image was found on the clipboard. On Facebook, right-click the poster and choose "Copy image" first.',
        );
        return;
      }
      _addPosters(pasted);
    } catch (_) {
      if (mounted) {
        setState(
          () => _formError = 'The browser did not allow reading the clipboard. Press Ctrl+V on this page instead, or upload the image.',
        );
      }
    }
  }

  /// Adds pasted, dropped or uploaded posters after checking type and size.
  void _addPosters(List<FacebookPoster> picked) {
    if (_reading || picked.isEmpty) return;
    try {
      final problem = picked.map(_imageProblem).whereType<String>().firstOrNull;
      if (problem != null) {
        setState(() => _formError = problem);
        return;
      }
      final next = [..._posters, ...picked];
      if (next.length > _maxPosters) {
        setState(
          () => _formError = 'Upload at most $_maxPosters posters per post.',
        );
        return;
      }
      final total = next.fold<int>(
        0,
        (sum, poster) => sum + poster.bytes.length,
      );
      if (total > _maxTotalPosterBytes) {
        setState(
          () => _formError = 'The posters together are over 15 MB. Use fewer or smaller images.',
        );
        return;
      }
      setState(() {
        _posters = next;
        _formError = null;
      });
    } finally {
      if (_dragging) setState(() => _dragging = false);
    }
  }

  Future<void> _readPost({bool manual = false}) async {
    setState(() => _linkTouched = true);
    if (!_linkValid) return;
    final text = _postTextController.text.trim();
    if (!manual && text.isEmpty && _posters.isEmpty) {
      setState(
        () => _formError =
            'Paste the post text or upload the hiring poster first.',
      );
      return;
    }
    setState(() {
      _reading = true;
      _formError = null;
      _offerBlankDraft = false;
    });
    try {
      final result = await widget.api.create(
        sourceUrl: _linkController.text.trim(),
        pageName: _pageNameController.text.trim(),
        postText: text,
        posters: manual ? const [] : _posters,
        manual: manual,
        recropLogo: !manual && _posters.isNotEmpty && _recropLogo,
      );
      if (!mounted) return;
      final created = _records(result['imports']);
      setState(() {
        _drafts = [...created, ..._drafts];
        _linkController.clear();
        _postTextController.clear();
        _posters = const [];
        _recropLogo = false;
        _linkTouched = false;
        _linkDuplicates = const [];
        _checkedLink = '';
      });
      AppToast.success(
        context,
        manual
            ? 'Blank draft created. Fill it in below.'
            : created.length == 1
            ? '1 draft created. Review it below before approving.'
            : '${created.length} drafts created, one per position. Review them below.',
      );
      _loadHistory();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _formError = _apiMessage(
          error,
          'The post could not be read. Check the PESO API and try again.',
        );
        _offerBlankDraft =
            error is PesoApiException &&
            error.details['canCreateManualDraft'] == true;
      });
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  void _replaceDraft(FacebookImportRecord record) {
    setState(() {
      if (record.status == 'draft') {
        _drafts = [
          for (final draft in _drafts) draft.id == record.id ? record : draft,
        ];
      } else {
        _drafts = _drafts.where((draft) => draft.id != record.id).toList();
      }
    });
    if (record.status != 'draft') _loadHistory();
  }

  Future<void> _archiveFromHistory(FacebookImportRecord record) async {
    final confirmed = await _confirm(
      context,
      title: 'Archive this import?',
      message: record.status == 'approved'
          ? 'The job will be hidden from job seekers. The import stays in history.'
          : 'The import moves to Archived and stays in history.',
      action: 'Archive',
    );
    if (!confirmed || !mounted) return;
    try {
      final result = await widget.api.archive(record.id);
      if (!mounted) return;
      final updated = FacebookImportRecord.fromJson(
        Map<String, dynamic>.from(result['import'] as Map),
      );
      _replaceDraft(updated);
      _loadHistory();
      AppToast.success(context, 'Import archived.');
    } catch (error) {
      if (mounted) {
        AppToast.error(
          context,
          _apiMessage(error, 'The import could not be archived.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 620;
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 0, vertical: compact ? 16 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildConnectionCard(context, compact),
              const SizedBox(height: 16),
              _buildSubmitCard(context, compact),
              const SizedBox(height: 32),
              _buildDraftsSection(context),
              const SizedBox(height: 32),
              _buildHistorySection(context, compact),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionCard(BuildContext context, bool compact) {
    return PesoCard(
      padding: EdgeInsets.all(compact ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.public_rounded, color: context.pesoAccent, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Official Facebook Page connection',
                  style: PesoType.sectionTitle(context),
                ),
              ),
              const PesoStatusBadge(
                label: 'Not configured',
                tone: PesoTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Manual post submission works now. JobKonek does not log in to '
            'Facebook or collect posts by itself. Page sync needs official '
            'Page access set up on the server; the access token is never '
            'sent to this app.',
            style: PesoType.body(context),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
              message: 'Needs official Page access on the server',
              // Shown as unavailable until Page access is set up on the server.
              child: Opacity(
                opacity: 0.5,
                child: PesoButton(
                  key: const ValueKey<String>('fb-sync-page'),
                  label: 'Sync Facebook Page',
                  icon: Icons.sync_rounded,
                  variant: PesoButtonVariant.secondary,
                  onPressed: null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitCard(BuildContext context, bool compact) {
    final showLinkError = _linkTouched && _linkProblem != null;
    final linkActions = [
      IconButton(
        key: const ValueKey<String>('fb-copy-link'),
        tooltip: 'Copy link',
        onPressed: _linkValid
            ? () => _copyLink(context, _linkController.text.trim())
            : null,
        icon: const Icon(Icons.copy_rounded),
      ),
      IconButton(
        key: const ValueKey<String>('fb-open-post'),
        tooltip: 'Open post',
        onPressed: _linkValid
            ? () => _openExternal(context, _linkController.text.trim())
            : null,
        icon: const Icon(Icons.open_in_new_rounded),
      ),
    ];
    return PesoCard(
      padding: EdgeInsets.all(compact ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Submit a Facebook post manually',
            style: PesoType.sectionTitle(context),
          ),
          const SizedBox(height: 6),
          Text(
            'Use this when Page sync is not available. Paste the public post '
            'link (it is kept as the source), then paste the post text, add the '
            'hiring posters, or both. '
            'Do not submit private-group content without permission.',
            style: PesoType.body(context),
          ),
          const SizedBox(height: 18),
          TextField(
            key: const ValueKey<String>('fb-page-name'),
            controller: _pageNameController,
            maxLength: 160,
            decoration: pesoInputDecoration(
              context,
              label: 'Facebook Page name',
              icon: Icons.flag_outlined,
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey<String>('fb-post-link'),
            controller: _linkController,
            focusNode: _linkFocus,
            keyboardType: TextInputType.url,
            decoration: pesoInputDecoration(
              context,
              label: 'Facebook post link',
              hintText: 'https://www.facebook.com/…/posts/…',
              icon: Icons.link_rounded,
              errorText: showLinkError ? _linkProblem : null,
              suffixIcon: compact
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: linkActions),
            ),
          ),
          if (compact)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: linkActions,
            ),
          if (_linkDuplicates.isNotEmpty) ...[
            const SizedBox(height: 10),
            PesoNotice(
              tone: PesoTone.warning,
              title: 'This link was already imported',
              message: _duplicateSummary(_linkDuplicates),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey<String>('fb-post-text'),
            controller: _postTextController,
            minLines: compact ? 4 : 5,
            maxLines: 12,
            maxLength: 20000,
            decoration: pesoInputDecoration(
              context,
              label: 'Post text',
              hintText: 'Copy the whole post from Facebook and paste it here.',
              icon: Icons.notes_rounded,
            ),
          ),
          const SizedBox(height: 8),
          _buildPosterPicker(context),
          if (_formError != null) ...[
            const SizedBox(height: 12),
            PesoNotice(message: _formError!, tone: PesoTone.danger),
          ],
          const SizedBox(height: 18),
          // Full width so the buttons sit on the right, like the Sync button.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 10,
              children: [
                PesoButton(
                  key: const ValueKey<String>('fb-blank-draft'),
                  label: 'Create blank draft',
                  icon: Icons.edit_note_rounded,
                  variant: _offerBlankDraft
                      ? PesoButtonVariant.primary
                      : PesoButtonVariant.secondary,
                  onPressed: _reading ? null : () => _readPost(manual: true),
                ),
                PesoButton(
                  key: const ValueKey<String>('fb-read-post'),
                  label: _reading ? 'Reading post…' : 'Read post with AI',
                  icon: Icons.auto_awesome_rounded,
                  loading: _reading,
                  onPressed: _reading ? null : () => _readPost(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'The AI only fills in what the post says. Anything it cannot find '
            'is left blank and highlighted for you to check.',
            style: PesoType.caption(context),
          ),
        ],
      ),
    );
  }

  Widget _buildPosterPicker(BuildContext context) {
    final canAdd = !_reading && _posters.length < _maxPosters;
    final pasteDrop = widget.listenForImages != null || imagePasteDropSupported;
    final accent = context.pesoAccent;
    return AnimatedContainer(
      key: const ValueKey<String>('fb-poster-drop-zone'),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _dragging
            ? accent.withValues(alpha: 0.10)
            : context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(
          color: _dragging ? accent : context.pesoBorder,
          width: _dragging ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _dragging ? Icons.file_download_outlined : Icons.image_outlined,
                color: _dragging ? accent : context.pesoTextMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _dragging
                      ? 'Drop the posters to add them'
                      : pasteDrop
                      ? 'Hiring posters: press Ctrl+V after "Copy image" on Facebook, drag images here, or upload them. Up to $_maxPosters JPG, PNG or WEBP, 8 MB each.'
                      : 'Hiring posters: up to $_maxPosters JPG, PNG or WEBP, 8 MB each.',
                  style: PesoType.body(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < _posters.length; index++) ...[
            _posterTile(context, _posters[index], index),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const ValueKey<String>('fb-pick-poster'),
                onPressed: canAdd ? _choosePoster : null,
                icon: Icon(
                  _posters.isEmpty
                      ? Icons.add_photo_alternate_outlined
                      : Icons.add_rounded,
                ),
                label: Text(
                  _posters.isEmpty
                      ? 'Upload posters'
                      : _posters.length < _maxPosters
                      ? 'Add another poster (${_posters.length} of $_maxPosters)'
                      : '$_maxPosters of $_maxPosters posters added',
                ),
              ),
              if (pasteDrop)
                OutlinedButton.icon(
                  key: const ValueKey<String>('fb-paste-poster'),
                  onPressed: canAdd ? _pastePosters : null,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('Paste copied image'),
                ),
            ],
          ),
          if (_posters.isNotEmpty) ...[
            const SizedBox(height: 6),
            // Own Material so the tile's ink shows on the drop zone colour.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                key: const ValueKey<String>('fb-recrop-logo'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _recropLogo,
                onChanged: _reading
                    ? null
                    : (value) => setState(() => _recropLogo = value ?? false),
                title: const Text(
                  'Crop a new company logo from the poster, even if one is already saved',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _posterTile(BuildContext context, FacebookPoster poster, int index) {
    return Container(
      key: ValueKey<String>('fb-poster-$index'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              poster.bytes,
              width: 56,
              height: 56,
              fit: BoxFit.cover,
              cacheWidth: 112,
              errorBuilder: (_, _, _) => Container(
                width: 56,
                height: 56,
                color: context.pesoBorder,
                child: const Icon(Icons.image_not_supported_outlined),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              poster.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PesoType.label(context),
            ),
          ),
          IconButton(
            key: ValueKey<String>('fb-remove-poster-$index'),
            tooltip: 'Remove poster',
            onPressed: _reading
                ? null
                : () =>
                      setState(() => _posters = [..._posters]..removeAt(index)),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildDraftsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Drafts to review (${_drafts.length})',
                style: PesoType.sectionTitle(context),
              ),
            ),
            IconButton(
              tooltip: 'Refresh drafts',
              onPressed: _draftsLoading ? null : _loadDrafts,
              icon: Icon(Icons.refresh, color: context.pesoTextMuted),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Check every field against the post. Approve publishes the job to '
          'Job Openings; nothing is published automatically.',
          style: PesoType.caption(context),
        ),
        const SizedBox(height: 12),
        if (_draftsLoading)
          const PesoSkeleton(height: 160, radius: PesoTokens.radiusLG)
        else if (_draftsError != null)
          PesoNotice(message: _draftsError!, tone: PesoTone.danger)
        else if (_drafts.isEmpty)
          const PesoCard(
            child: PesoEmptyState(
              icon: Icons.inbox_outlined,
              title: 'No drafts waiting',
              message: 'Read a Facebook post above to create drafts.',
            ),
          )
        else
          for (final draft in _drafts)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _FacebookDraftEditor(
                key: ValueKey<String>('fb-draft-${draft.id}'),
                record: draft,
                api: widget.api,
                onChanged: _replaceDraft,
                pickImage: widget.pickPoster ?? _pickPostersFromDevice,
                readClipboard:
                    widget.readClipboard ??
                    (imagePasteDropSupported ? _readClipboardPosters : null),
              ),
            ),
      ],
    );
  }

  Widget _buildHistorySection(BuildContext context, bool compact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Import History', style: PesoType.sectionTitle(context)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: compact ? double.infinity : 320,
              child: TextField(
                key: const ValueKey<String>('fb-history-search'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _loadHistory(),
                decoration: pesoInputDecoration(
                  context,
                  label: 'Search title, company or link',
                  icon: Icons.search_rounded,
                  suffixIcon: IconButton(
                    tooltip: 'Search',
                    onPressed: _loadHistory,
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
                ),
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('fb-history-dates'),
              onPressed: () async {
                final now = DateTime.now();
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(now.year - 3),
                  lastDate: DateTime(now.year, now.month, now.day),
                  initialDateRange: _dateRange,
                );
                if (picked == null || !mounted) return;
                setState(() => _dateRange = picked);
                _loadHistory();
              },
              icon: const Icon(Icons.date_range_rounded),
              label: Text(
                _dateRange == null
                    ? 'Any date'
                    : '${_day(_dateRange!.start)} to ${_day(_dateRange!.end)}',
              ),
            ),
            if (_dateRange != null)
              TextButton(
                onPressed: () {
                  setState(() => _dateRange = null);
                  _loadHistory();
                },
                child: const Text('Clear dates'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final status in const [
              '',
              'draft',
              'approved',
              'rejected',
              'archived',
            ])
              ChoiceChip(
                key: ValueKey<String>(
                  'fb-history-status-${status.isEmpty ? 'all' : status}',
                ),
                label: Text(status.isEmpty ? 'All' : _statusLabels[status]!),
                selected: _statusFilter == status,
                onSelected: (_) {
                  setState(() => _statusFilter = status);
                  _loadHistory();
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_historyLoading)
          const PesoSkeleton(height: 120, radius: PesoTokens.radiusLG)
        else if (_historyError != null)
          PesoNotice(message: _historyError!, tone: PesoTone.danger)
        else if (_history.isEmpty)
          const PesoCard(
            child: PesoEmptyState(
              icon: Icons.history_rounded,
              title: 'No imports found',
              message: 'Try another search or filter.',
            ),
          )
        else
          PesoCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (!compact) _historyHeader(context),
                for (var index = 0; index < _history.length; index++) ...[
                  if (index > 0 || !compact)
                    Divider(height: 1, color: context.pesoBorder),
                  _historyRow(context, _history[index], compact),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _historyHeader(BuildContext context) {
    final style = PesoType.caption(context)
        .copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text('Position and company', style: style)),
          Expanded(flex: 4, child: Text('Post link', style: style)),
          Expanded(flex: 2, child: Text('Imported', style: style)),
          Expanded(flex: 2, child: Text('Status', style: style)),
          SizedBox(width: 150, child: Text('Actions', style: style)),
        ],
      ),
    );
  }

  Widget _historyRow(
    BuildContext context,
    FacebookImportRecord record,
    bool compact,
  ) {
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          record.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: PesoType.label(context)
              .copyWith(color: context.pesoTextPrimary),
        ),
        Text(
          record.company,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PesoType.caption(context),
        ),
      ],
    );
    final link = Text(
      record.sourceUrl,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: PesoType.caption(context).copyWith(color: context.pesoLink),
    );
    final status = Align(
      alignment: Alignment.centerLeft,
      child: PesoStatusChip(
        label: _statusLabels[record.status] ?? record.status,
        tone: _statusTone(record.status),
        dense: true,
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Open post',
          onPressed: () => _openExternal(context, record.sourceUrl),
          icon: const Icon(Icons.open_in_new_rounded, size: 20),
        ),
        IconButton(
          tooltip: 'Copy link',
          onPressed: () => _copyLink(context, record.sourceUrl),
          icon: const Icon(Icons.copy_rounded, size: 20),
        ),
        IconButton(
          key: ValueKey<String>('fb-history-archive-${record.id}'),
          tooltip: 'Archive',
          onPressed: record.status == 'archived'
              ? null
              : () => _archiveFromHistory(record),
          icon: const Icon(Icons.archive_outlined, size: 20),
        ),
      ],
    );
    if (compact) {
      return Padding(
        key: ValueKey<String>('fb-history-row-${record.id}'),
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: 8),
                PesoStatusChip(
                  label: _statusLabels[record.status] ?? record.status,
                  tone: _statusTone(record.status),
                  dense: true,
                ),
              ],
            ),
            const SizedBox(height: 4),
            link,
            Row(
              children: [
                Text(_day(record.createdAt), style: PesoType.caption(context)),
                const Spacer(),
                actions,
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      key: ValueKey<String>('fb-history-row-${record.id}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(flex: 4, child: titleBlock),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: link),
          Expanded(
            flex: 2,
            child: Text(
              _day(record.createdAt),
              style: PesoType.caption(context),
            ),
          ),
          Expanded(flex: 2, child: status),
          SizedBox(width: 150, child: actions),
        ],
      ),
    );
  }
}

String _duplicateSummary(List<Map<String, dynamic>> duplicates) {
  final lines = duplicates.take(4).map((item) {
    final what = [
      item['title']?.toString() ?? '',
      item['company']?.toString() ?? '',
    ].where((part) => part.trim().isNotEmpty).join(', ');
    final where = item['where'] == 'job'
        ? 'already published'
        : 'import (${_statusLabels[item['status']] ?? item['status'] ?? 'draft'})';
    final reason = item['type'] == 'same_link'
        ? 'Same post link'
        : 'Same position and company';
    return '$reason: ${what.isEmpty ? 'untitled' : what}, $where';
  }).toList();
  if (duplicates.length > 4) lines.add('and ${duplicates.length - 4} more');
  return lines.join('\n');
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('fb-confirm-action'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result == true;
}

/// Returns the (possibly empty) reason, or null when cancelled. The dialog owns
/// its text controller so it outlives the closing animation.
class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog();

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject this draft?'),
      content: TextField(
        key: const ValueKey<String>('fb-reject-reason'),
        controller: _controller,
        maxLength: 300,
        decoration: const InputDecoration(
          labelText: 'Reason (optional)',
          hintText: 'e.g. Post has expired',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('fb-confirm-action'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Draft editor
// ---------------------------------------------------------------------------

class _FacebookDraftEditor extends StatefulWidget {
  const _FacebookDraftEditor({
    super.key,
    required this.record,
    required this.api,
    required this.onChanged,
    required this.pickImage,
    this.readClipboard,
  });

  final FacebookImportRecord record;
  final FacebookImportApi api;
  final ValueChanged<FacebookImportRecord> onChanged;
  final FacebookPosterPicker pickImage;
  final FacebookClipboardReader? readClipboard;

  @override
  State<_FacebookDraftEditor> createState() => _FacebookDraftEditorState();
}

class _FacebookDraftEditorState extends State<_FacebookDraftEditor> {
  final Map<String, TextEditingController> _controllers = {};
  late String _category;
  String? _busy;
  String? _error;
  List<String> _serverMissing = const [];

  /// The logo the admin looked at and chose with "Use this logo". A different
  /// logo (replaced or re-suggested) must be confirmed again.
  String? _confirmedLogoId;

  bool get _useLogo =>
      widget.record.logo != null && widget.record.logo!.id == _confirmedLogoId;

  @override
  void initState() {
    super.initState();
    _fill(widget.record);
  }

  void _fill(FacebookImportRecord record) {
    for (final key in [...kFacebookDraftFields, 'recruitmentDate']) {
      final raw = record.fields[key];
      final text = raw is List
          ? raw.map((item) => item.toString()).join('\n')
          : raw?.toString() ?? '';
      final existing = _controllers[key];
      if (existing == null) {
        // Text is set before listening, so filling never rebuilds mid-init.
        _controllers[key] = TextEditingController(text: text)
          ..addListener(_onFieldChanged);
      } else if (existing.text != text) {
        existing.text = text;
      }
    }
    final category = record.fields['category']?.toString() ?? '';
    _category = PesoJobCategories.choices.contains(category)
        ? category
        : PesoJobCategories.walkInApplication;
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _FacebookDraftEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The server returns cleaned values after a save; show exactly those.
    if (!identical(oldWidget.record, widget.record)) _fill(widget.record);
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> get _fields {
    final fields = <String, dynamic>{};
    for (final key in kFacebookDraftFields) {
      final text = _controllers[key]!.text.trim();
      if (_listFields.contains(key)) {
        fields[key] = text
            .split('\n')
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty)
            .toList();
      } else if (key == 'vacancies') {
        fields[key] = int.tryParse(text);
      } else {
        fields[key] = text;
      }
    }
    fields['category'] = _category;
    fields['recruitmentDate'] = _controllers['recruitmentDate']!.text.trim();
    return fields;
  }

  bool _isEmpty(String key) =>
      _controllers[key]!.text.trim().isEmpty ||
      (key == 'vacancies' &&
          (int.tryParse(_controllers[key]!.text.trim()) ?? 0) < 1);

  bool get _needsRecruitmentDate =>
      _category == PesoJobCategories.localRecruitmentActivity;

  List<String> get _blocking => [
    for (final key in kFacebookDraftFields)
      if (_requiredFields.contains(key) && _isEmpty(key)) key,
    if (_needsRecruitmentDate && _isEmpty('recruitmentDate')) 'recruitmentDate',
  ];

  List<String> get _missingOptional => [
    for (final key in kFacebookDraftFields)
      if (!_requiredFields.contains(key) && _isEmpty(key)) key,
  ];

  FacebookImportRecord _recordFrom(Map<String, dynamic> result) =>
      FacebookImportRecord.fromJson(
        Map<String, dynamic>.from(result['import'] as Map),
      );

  Future<void> _run(String action, Future<void> Function() task) async {
    if (_busy != null) return;
    setState(() {
      _busy = action;
      _error = null;
    });
    try {
      await task();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _apiMessage(
          error,
          'The PESO API could not complete this action.',
        );
        if (error is PesoApiException &&
            error.details['missingFields'] is List) {
          _serverMissing = (error.details['missingFields'] as List)
              .map((item) => item.toString())
              .toList();
        }
      });
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _save() => _run('save', () async {
    final result = await widget.api.update(widget.record.id, _fields);
    if (!mounted) return;
    final updated = _recordFrom(result);
    widget.onChanged(updated);
    AppToast.success(context, 'Draft saved.');
  });

  Future<void> _approve() async {
    if (_blocking.isNotEmpty) {
      setState(() {
        _serverMissing = _blocking;
        _error = 'Fill in the highlighted fields before approving.';
      });
      return;
    }
    final logo = widget.record.logo;
    if (logo != null && !_useLogo) {
      setState(
        () => _error = 'Check the company logo first: choose "Use this logo" or "Remove logo".',
      );
      return;
    }
    PesoApiException? duplicateWarning;
    await _run('approve', () async {
      try {
        _published(
          await widget.api.approve(
            widget.record.id,
            fields: _fields,
            useLogo: logo == null ? null : true,
            logoId: logo?.id,
          ),
        );
      } on PesoApiException catch (error) {
        if (error.code != 'duplicate_warning') rethrow;
        duplicateWarning = error;
      }
    });
    final warning = duplicateWarning;
    if (warning == null || !mounted) return;
    // Ask outside the busy state, so the button is not left spinning.
    final duplicates = warning.details['duplicates'] is List
        ? (warning.details['duplicates'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : <Map<String, dynamic>>[];
    final proceed = await _confirm(
      context,
      title: 'Possible duplicate',
      message:
          '${warning.message}\n\n${_duplicateSummary(duplicates)}\n\nPublish this job anyway?',
      action: 'Publish anyway',
    );
    if (!proceed || !mounted) return;
    await _run('approve', () async {
      _published(
        await widget.api.approve(
          widget.record.id,
          fields: _fields,
          confirmDuplicate: true,
          useLogo: logo == null ? null : true,
          logoId: logo?.id,
        ),
      );
    });
  }

  Future<void> _setLogo(String action, {FacebookPoster? image}) =>
      _run('logo', () async {
        final result = await widget.api.setLogo(
          widget.record.id,
          action: action,
          image: image,
        );
        if (!mounted) return;
        final updated = _recordFrom(result);
        // A replacement the admin just chose and saw counts as confirmed.
        _confirmedLogoId = action == 'upload' ? updated.logo?.id : null;
        widget.onChanged(updated);
      });

  Future<void> _replaceLogo({required bool fromClipboard}) async {
    List<FacebookPoster> images;
    try {
      images = fromClipboard
          ? await widget.readClipboard!()
          : await widget.pickImage();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = fromClipboard
              ? 'The browser did not allow reading the clipboard. Upload the logo instead.'
              : 'The image could not be opened. Try another file.',
        );
      }
      return;
    }
    if (!mounted) return;
    if (images.isEmpty) {
      if (fromClipboard) {
        setState(
          () => _error =
              'No image was found on the clipboard. Copy the logo first.',
        );
      }
      return;
    }
    final problem = _imageProblem(images.first);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    await _setLogo('upload', image: images.first);
  }

  void _published(Map<String, dynamic> result) {
    if (!mounted) return;
    widget.onChanged(_recordFrom(result));
    AppToast.success(context, 'Approved. The job is now live in Job Openings.');
  }

  Future<void> _reject() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectReasonDialog(),
    );
    if (reason == null || !mounted) return;
    await _run('reject', () async {
      final result = await widget.api.reject(widget.record.id, reason: reason);
      if (!mounted) return;
      widget.onChanged(_recordFrom(result));
      AppToast.info(context, 'Draft rejected. It will not be published.');
    });
  }

  Future<void> _archive() async {
    final confirmed = await _confirm(
      context,
      title: 'Archive this draft?',
      message: 'It moves to Archived in Import History and is never published.',
      action: 'Archive',
    );
    if (!confirmed || !mounted) return;
    await _run('archive', () async {
      final result = await widget.api.archive(widget.record.id);
      if (!mounted) return;
      widget.onChanged(_recordFrom(result));
      AppToast.info(context, 'Draft archived.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final blocking = _blocking;
    final optionalMissing = _missingOptional;
    final title = _controllers['title']!.text.trim();
    final company = _controllers['company']!.text.trim();
    return PesoCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PesoIconBadge(icon: Icons.work_outline_rounded, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? 'Untitled position' : title,
                      style: PesoType.label(
                        context,
                      ).copyWith(color: context.pesoTextPrimary, fontSize: 16),
                    ),
                    Text(
                      [
                        if (company.isNotEmpty) company,
                        record.extractedBy == 'gemini'
                            ? 'Read by AI'
                            : 'Entered by admin',
                        'Imported ${_day(record.createdAt)}',
                      ].join(', '),
                      style: PesoType.caption(context),
                    ),
                  ],
                ),
              ),
              const PesoStatusChip(
                label: 'Draft',
                tone: PesoTone.warning,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.link_rounded, size: 16, color: context.pesoTextMuted),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  record.sourceUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PesoType.caption(context)
                      .copyWith(color: context.pesoLink),
                ),
              ),
              TextButton.icon(
                onPressed: () => _copyLink(context, record.sourceUrl),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy link'),
              ),
              TextButton.icon(
                onPressed: () => _openExternal(context, record.sourceUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open post'),
              ),
            ],
          ),
          if (record.duplicates.isNotEmpty) ...[
            const SizedBox(height: 8),
            PesoNotice(
              tone: PesoTone.warning,
              title: 'Possible duplicate',
              message: _duplicateSummary(record.duplicates),
            ),
          ],
          const SizedBox(height: 12),
          _buildLogoPanel(context, company),
          if (blocking.isNotEmpty || optionalMissing.isNotEmpty) ...[
            const SizedBox(height: 8),
            PesoNotice(
              tone: blocking.isEmpty ? PesoTone.info : PesoTone.warning,
              title: blocking.isEmpty
                  ? 'Some details were not in the post'
                  : 'Needed before approving',
              message: [
                if (blocking.isNotEmpty)
                  'Required: ${blocking.map((key) => _fieldLabels[key]).join(', ')}.',
                if (optionalMissing.isNotEmpty)
                  'Not found (optional): ${optionalMissing.map((key) => _fieldLabels[key]).join(', ')}.',
              ].join('\n'),
            ),
          ],
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              final half = constraints.maxWidth >= 640
                  ? (constraints.maxWidth - gap) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final key in kFacebookDraftFields)
                    SizedBox(
                      width: _longFields.contains(key)
                          ? constraints.maxWidth
                          : half,
                      child: _field(context, key),
                    ),
                  SizedBox(width: half, child: _categoryField(context)),
                  if (_needsRecruitmentDate)
                    SizedBox(
                      width: half,
                      child: _field(context, 'recruitmentDate'),
                    ),
                ],
              );
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            PesoNotice(message: _error!, tone: PesoTone.danger),
          ],
          const SizedBox(height: 16),
          // Full width so the buttons sit on the right, like the Sync button.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                PesoButton(
                  key: ValueKey<String>('fb-archive-${record.id}'),
                  label: 'Archive',
                  icon: Icons.archive_outlined,
                  variant: PesoButtonVariant.text,
                  onPressed: _busy == null ? _archive : null,
                ),
                PesoButton(
                  key: ValueKey<String>('fb-reject-${record.id}'),
                  label: 'Reject',
                  icon: Icons.block_rounded,
                  variant: PesoButtonVariant.danger,
                  loading: _busy == 'reject',
                  onPressed: _busy == null ? _reject : null,
                ),
                PesoButton(
                  key: ValueKey<String>('fb-save-${record.id}'),
                  label: 'Save draft',
                  icon: Icons.save_outlined,
                  variant: PesoButtonVariant.secondary,
                  loading: _busy == 'save',
                  onPressed: _busy == null ? _save : null,
                ),
                PesoButton(
                  key: ValueKey<String>('fb-approve-${record.id}'),
                  label: 'Approve and publish',
                  icon: Icons.check_circle_outline_rounded,
                  loading: _busy == 'approve',
                  onPressed: _busy == null ? _approve : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogoPanel(BuildContext context, String company) {
    final logo = widget.record.logo;
    final id = widget.record.id;
    final idle = _busy == null;
    final confirmed = logo != null && _useLogo;
    final accent = context.pesoAccent;
    final preview = Container(
      width: 72,
      height: 72,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        // Logos are made for light backgrounds, also in dark mode.
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: context.pesoBorder),
      ),
      child: logo?.bytes != null
          ? Image.memory(
              logo!.bytes!,
              key: ValueKey<String>('fb-logo-preview-$id'),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  PesoEmployerLogo(company: company, size: 56),
            )
          : PesoEmployerLogo(company: company, size: 56),
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (logo != null)
          FilterChip(
            key: ValueKey<String>('fb-logo-use-$id'),
            selected: confirmed,
            showCheckmark: true,
            label: const Text('Use this logo'),
            onSelected: idle
                ? (value) => setState(() {
                    _confirmedLogoId = value ? logo.id : null;
                    if (value) _error = null;
                  })
                : null,
          ),
        OutlinedButton.icon(
          key: ValueKey<String>('fb-logo-upload-$id'),
          onPressed: idle ? () => _replaceLogo(fromClipboard: false) : null,
          icon: const Icon(Icons.upload_rounded, size: 18),
          label: Text(logo == null ? 'Upload logo' : 'Replace (upload)'),
        ),
        if (widget.readClipboard != null)
          OutlinedButton.icon(
            key: ValueKey<String>('fb-logo-paste-$id'),
            onPressed: idle ? () => _replaceLogo(fromClipboard: true) : null,
            icon: const Icon(Icons.content_paste_rounded, size: 18),
            label: Text(logo == null ? 'Paste logo' : 'Replace (paste)'),
          ),
        if (logo == null)
          TextButton(
            key: ValueKey<String>('fb-logo-saved-$id'),
            onPressed: idle ? () => _setLogo('saved') : null,
            child: const Text('Use saved logo'),
          )
        else
          TextButton.icon(
            key: ValueKey<String>('fb-logo-remove-$id'),
            onPressed: idle ? () => _setLogo('remove') : null,
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Remove logo'),
          ),
      ],
    );
    return Container(
      key: ValueKey<String>('fb-logo-panel-$id'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: confirmed
            ? accent.withValues(alpha: 0.08)
            : context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: confirmed ? accent : context.pesoBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          preview,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Company logo',
                  style: PesoType.label(context)
                      .copyWith(color: context.pesoTextPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  logo == null
                      ? 'No logo. Job seekers will see the company initials.'
                      : confirmed
                      ? '${logo.sourceLabel}. It will be shown on this job after you approve.'
                      : '${logo.sourceLabel}. Check it, then choose "Use this logo" or remove it.',
                  style: PesoType.caption(context),
                ),
                const SizedBox(height: 10),
                actions,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, String key) {
    final empty = _isEmpty(key);
    final required =
        _requiredFields.contains(key) ||
        (key == 'recruitmentDate' && _needsRecruitmentDate);
    final flaggedByServer = _serverMissing.contains(key);
    final warning = PesoToneColors.of(
      context,
      required ? PesoTone.warning : PesoTone.info,
    ).foreground;
    var decoration = pesoInputDecoration(
      context,
      label: required ? '${_fieldLabels[key]} *' : _fieldLabels[key]!,
    );
    if (empty) {
      final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        borderSide: BorderSide(
          color: warning,
          width: required || flaggedByServer ? 1.6 : 1.1,
        ),
      );
      decoration = decoration.copyWith(
        enabledBorder: border,
        helperText: required
            ? 'Not found in the post. Required before approving.'
            : 'Not found in the post. Leave blank if it is not stated.',
        helperStyle: TextStyle(color: warning, fontSize: 12),
        helperMaxLines: 2,
      );
    }
    return TextField(
      key: ValueKey<String>('fb-field-${widget.record.id}-$key'),
      controller: _controllers[key],
      enabled: _busy == null,
      keyboardType: key == 'vacancies'
          ? TextInputType.number
          : _longFields.contains(key)
          ? TextInputType.multiline
          : TextInputType.text,
      inputFormatters: key == 'vacancies'
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      minLines: _longFields.contains(key) ? 3 : 1,
      maxLines: _longFields.contains(key) ? 8 : 1,
      decoration: decoration,
    );
  }

  Widget _categoryField(BuildContext context) {
    return DropdownButtonFormField<String>(
      key: ValueKey<String>('fb-field-${widget.record.id}-category'),
      initialValue: _category,
      isExpanded: true,
      dropdownColor: context.pesoSurface,
      decoration: pesoInputDecoration(context, label: 'Job category *'),
      items: [
        for (final category in PesoJobCategories.choices)
          DropdownMenuItem(
            value: category,
            child: Text(
              PesoJobCategories.labelWithShortName(category),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy != null
          ? null
          : (value) => setState(
              () => _category = value ?? PesoJobCategories.walkInApplication,
            ),
    );
  }
}
