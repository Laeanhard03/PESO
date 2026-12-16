import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../peso_logic/peso_ai_engine.dart';
import '../../peso_logic/resume_autofill.dart';
import '../../peso_models/profile_artifact.dart';
import '../../peso_services/app_toast.dart';
import 'peso_components.dart';
import 'peso_theme.dart';

typedef HostedResumeProfileReader = Future<Map<String, dynamic>> Function({
  required List<ProfileArtifactInput> artifacts,
  required String rawText,
  required bool persist,
});

/// What happened when the applicant was offered hosted resume processing.
class ResumeAutofillResult {
  const ResumeAutofillResult({
    required this.consented,
    this.canProceed = true,
    this.extracted = const <String, dynamic>{},
    this.autofill,
  });

  /// The applicant allowed resume processing (RA 10173 consent).
  final bool consented;

  /// False when a scan failed and the applicant chose not to open NSRP.
  final bool canProceed;

  /// Raw reader output (empty when declined, unreadable or unavailable).
  final Map<String, dynamic> extracted;

  /// Suggestions for the NSRP form, or null when there is nothing to fill.
  final Map<String, dynamic>? autofill;
}

/// Asks for consent under the Data Privacy Act of 2012 (RA 10173) before the
/// selected resume/NSRP documents and related profile data are processed by
/// JobKonek's hosted ChatGPT worker. Returns true only when the applicant agrees.
Future<bool> askResumeProcessingConsent(
  BuildContext context, {
  bool profileWillBeSaved = false,
}) async {
  final agreed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) =>
        _ResumeProcessingConsentDialog(profileWillBeSaved: profileWillBeSaved),
  );
  return agreed == true;
}

/// Processing consent → hosted ChatGPT worker and JobKonek MCP reader
/// (nothing saved yet) → NSRP suggestions. No applicant OCR or local resume
/// field extractor is used.
/// Never throws: when the document cannot be read
/// the applicant gets a clear message and fills in the form themselves.
///
/// [prepareArtifacts] runs after consent, inside the progress dialog (for
/// example, to store an uploaded file and return its owner-scoped ID). The
/// hosted profile reader starts only after the prepared artifact list is available.
Future<ResumeAutofillResult> readResumeForNsrpAutofill(
  BuildContext context, {
  List<ProfileArtifactInput> artifacts = const <ProfileArtifactInput>[],
  String rawText = '',
  required String source,
  Future<List<ProfileArtifactInput>?> Function()? prepareArtifacts,
  HostedResumeProfileReader? hostedProfileReader,
  bool profileWillBeSaved = false,
}) async {
  final hasSource =
      rawText.trim().isNotEmpty ||
      artifacts.any((item) => item.includeInProfileWorker);
  if (!hasSource) {
    AppToast.info(
      context,
      'There was no supported resume or NSRP document to read. Please fill in the form yourself.',
    );
    return const ResumeAutofillResult(consented: false);
  }
  if (!await askResumeProcessingConsent(
    context,
    profileWillBeSaved: profileWillBeSaved,
  )) {
    if (context.mounted) {
      AppToast.info(
        context,
        'Okay — JobKonek will not read your documents for suggestions. Please fill in the form yourself.',
      );
    }
    return const ResumeAutofillResult(consented: false);
  }
  if (!context.mounted) return const ResumeAutofillResult(consented: true, canProceed: false);

  final navigator = Navigator.of(context, rootNavigator: true);
  final finished = ValueNotifier<bool>(false);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReadingResumeProgressDialog(finished: finished),
  );
  var extracted = <String, dynamic>{};
  String? problem;
  try {
    final prepared = prepareArtifacts == null
        ? List<ProfileArtifactInput>.of(artifacts)
        : await prepareArtifacts();
    if (prepared == null) {
      problem =
          'Your document could not be prepared for reading. Please fill in '
          'the form yourself; you can try again later from your profile.';
    } else {
      extracted = hostedProfileReader == null
          ? await PesoAIEngine.generateProfile(
              processingConsent: true,
              artifacts: prepared,
              rawText: rawText,
              persist: false,
            )
          : await hostedProfileReader(
              artifacts: prepared,
              rawText: rawText,
              persist: false,
            );
      if (!resumeHasReadableFacts(extracted)) {
        problem =
            'JobKonek’s ChatGPT worker could not read enough details from your '
            'documents. The file may be damaged, unclear, or contain pages '
            'with no readable text. Please fill in the form yourself.';
      }
    }
  } catch (error) {
    debugPrint('[AUTOFILL] Resume reading unavailable (${error.runtimeType}).');
    problem =
        'JobKonek could not read your document right now. Please fill in '
        'the form yourself; nothing was lost.';
  } finally {
    // Only a successful result may show the completion message.
    if (problem == null) {
      finished.value = true;
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (navigator.canPop()) navigator.pop();
    finished.dispose();
  }

  if (problem != null) {
    if (!context.mounted) return const ResumeAutofillResult(consented: true, canProceed: false);
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        key: const Key('resume-reading-failure'),
        title: const Text('Resume reading did not finish'),
        content: const Text('Your document is safe. You can stay here and retry the scan, or choose to fill in NSRP yourself. JobKonek will not open NSRP automatically.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Stay here and retry')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Continue manually')),
        ],
      ),
    );
    return ResumeAutofillResult(consented: true, canProceed: proceed == true);
  }
  final autofill = buildNsrpAutofill(extracted, source: source);
  if (context.mounted) {
    AppToast.success(
      context,
      'JobKonek’s ChatGPT worker read your document pages. Suggested fields are marked in blue — review them before saving.',
    );
  }
  return ResumeAutofillResult(
    consented: true,
    extracted: extracted,
    autofill: autofillHasValues(autofill) ? autofill : null,
  );
}

/// Re-reads the newest already-saved uploaded resume when an applicant returns
/// to finish a missing NSRP form. The server fetches the owner-scoped artifact
/// by ID after the applicant grants hosted processing consent.
Future<ResumeAutofillResult?> readSavedResumeForNsrpAutofill(
  BuildContext context, {
  required List<Map<String, dynamic>> savedArtifacts,
  HostedResumeProfileReader? hostedProfileReader,
}) async {
  final candidates = savedArtifacts
      .where((record) => record['category']?.toString() == 'resume_upload')
      .toList();
  int timestamp(Map<String, dynamic> record) {
    final value = record['uploadedAt'];
    if (value is DateTime) return value.millisecondsSinceEpoch;
    return DateTime.tryParse(value?.toString() ?? '')?.millisecondsSinceEpoch ??
        0;
  }

  candidates.sort((left, right) => timestamp(right).compareTo(timestamp(left)));

  final supportedMimeTypes = <String>{
    ...profileFileTypes.values,
    'text/rtf',
    'application/pdf',
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/bmp',
    'image/gif',
  };
  for (final record in candidates) {
    final id = record['id']?.toString().trim() ?? '';
    final storagePath = record['storagePath']?.toString().trim() ?? '';
    final artifactId = id.isNotEmpty ? id : storagePath;
    if (artifactId.isEmpty) continue;

    final rawFileName = record['fileName']?.toString().trim() ?? '';
    final fileName = rawFileName.isEmpty
        ? 'resume.pdf'
        : rawFileName.split(RegExp(r'[/\\]')).last;
    var mimeType = record['mimeType']?.toString().trim().toLowerCase() ?? '';
    if (!supportedMimeTypes.contains(mimeType)) {
      final extension = fileName.split('.').last.toLowerCase();
      mimeType = profileFileTypes[extension] ?? '';
    }
    if (!supportedMimeTypes.contains(mimeType)) continue;

    final artifact = ProfileArtifactInput(
      fileName: fileName,
      category: 'resume_upload',
      mimeType: mimeType,
      bytes: Uint8List(0),
      storedArtifactId: artifactId,
    );
    return readResumeForNsrpAutofill(
      context,
      artifacts: <ProfileArtifactInput>[artifact],
      source: 'resume_upload',
      hostedProfileReader: hostedProfileReader,
    );
  }
  return null;
}

class _ResumeProcessingConsentDialog extends StatelessWidget {
  const _ResumeProcessingConsentDialog({required this.profileWillBeSaved});

  final bool profileWillBeSaved;

  @override
  Widget build(BuildContext context) {
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: context.pesoAccent),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: PesoType.body(context))),
        ],
      ),
    );
    return AlertDialog(
      key: const Key('resume-processing-consent-dialog'),
      title: const Text('Let JobKonek read your documents with ChatGPT?'),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Data Privacy Act of 2012 (RA 10173)',
                style: PesoType.label(context),
              ),
              const SizedBox(height: 12),
              point(
                Icons.description_outlined,
                'Your resume document may already be stored in your private '
                'PESO account. JobKonek stores new uploads there too. Resume '
                'and NSRP page images are shown to ChatGPT through JobKonek. '
                'This sends the full page image for processing, including visible '
                'personal details. The worker is instructed not to return government ID numbers.',
              ),
              point(
                Icons.lock_outline_rounded,
                'If shown on the page, your birth date, place of birth, sex, '
                'religion, height or civil status may appear as editable suggestions. '
                'These details are excluded from job matching.',
              ),
              point(
                Icons.edit_note_rounded,
                profileWillBeSaved
                    ? 'JobKonek saves extracted resume details to your profile for job recommendations. '
                      'NSRP form suggestions are separate and are not submitted automatically. '
                      'Review saved suggestions and any differences before submitting your form.'
                    : 'For this preview, suggestions are not saved to your NSRP form or profile. '
                      'You can review and edit them before saving your profile.',
              ),
              point(
                Icons.shield_outlined,
                'Once you save your profile with processing enabled, JobKonek '
                'automatically reads your latest resume and NSRP when either is '
                'replaced and refreshes your job matches. ChatGPT can make mistakes. '
                'You can decline and fill in the form yourself.',
              ),
            ],
          ),
        ),
      ),
      actionsOverflowButtonSpacing: 8,
      actions: [
        PesoButton(
          label: 'No, I will fill it in',
          variant: PesoButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        PesoButton(
          key: const Key('resume-processing-consent-allow'),
          label: 'Yes, read my documents',
          icon: Icons.auto_awesome_rounded,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// "Reading your resume" with a progress bar, the step being done and the
/// seconds so far. The hosted reader does not report its own progress, so the bar is an
/// estimate from measured reading times (usually 2–10 seconds): it moves
/// quickly at first, slows near the end and fills up when reading is done.
class ReadingResumeProgressDialog extends StatefulWidget {
  const ReadingResumeProgressDialog({super.key, required this.finished});

  final ValueListenable<bool> finished;

  @override
  State<ReadingResumeProgressDialog> createState() =>
      _ReadingResumeProgressDialogState();
}

class _ReadingResumeProgressDialogState
    extends State<ReadingResumeProgressDialog> {
  // Counted in timer ticks (200 ms each).
  int _ticks = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() => _ticks++);
    });
    widget.finished.addListener(_onFinished);
  }

  void _onFinished() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.finished.removeListener(_onFinished);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.finished.value;
    final seconds = _ticks * 0.2;
    final estimate = done ? 1.0 : 0.95 * (1 - math.exp(-seconds / 4));
    final step = done
        ? 'Done! Preparing NSRP suggestions…'
        : seconds < 1.5
        ? 'Connecting to the PESO JobKonek server for resume reading…'
        : seconds < 12
        ? 'ChatGPT is reading your document pages and preparing profile details…'
        : 'The hosted ChatGPT worker is still reading your documents. Please wait…';
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const Key('resume-reading-progress'),
        title: const Text('Reading your resume'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(step, style: PesoType.body(context)),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: estimate),
                  duration: const Duration(milliseconds: 250),
                  builder: (context, value, _) => LinearProgressIndicator(
                    key: const Key('resume-reading-bar'),
                    value: value,
                    minHeight: 8,
                    color: context.pesoAccent,
                    backgroundColor: context.pesoBorder,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Scanned pages may take a little longer',
                      style: PesoType.caption(context),
                    ),
                  ),
                  Text(
                    '${seconds.floor()} s',
                    key: const Key('resume-reading-seconds'),
                    style: PesoType.caption(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
