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

/// What happened when the applicant was offered AI reading of their resume.
class ResumeAutofillResult {
  const ResumeAutofillResult({
    required this.consented,
    this.extracted = const <String, dynamic>{},
    this.autofill,
  });

  /// The applicant allowed the AI to read the resume (RA 10173 consent).
  final bool consented;

  /// Raw reader output (empty when declined, unreadable or unavailable).
  final Map<String, dynamic> extracted;

  /// Suggestions for the NSRP form, or null when there is nothing to fill.
  final Map<String, dynamic>? autofill;
}

/// Asks for consent under the Data Privacy Act of 2012 (RA 10173) before the
/// resume is read by AI. Returns true only when the applicant agrees.
Future<bool> askResumeAiConsent(BuildContext context) async {
  final agreed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => const _ResumeAiConsentDialog(),
  );
  return agreed == true;
}

/// Consent → AI reading (existing Gemini reader via the PESO API, nothing
/// saved yet) → NSRP suggestions. Never throws: when the resume cannot be read
/// the applicant gets a clear message and fills in the form themselves.
///
/// [beforeRead] runs after consent, inside the progress dialog (for example
/// to store the uploaded file first). Returning false skips the AI reading.
Future<ResumeAutofillResult> readResumeForNsrpAutofill(
  BuildContext context, {
  List<ProfileArtifactInput> artifacts = const <ProfileArtifactInput>[],
  String rawText = '',
  required String source,
  Future<bool> Function()? beforeRead,
}) async {
  final hasSource =
      rawText.trim().isNotEmpty || artifacts.any((item) => item.includeInAi);
  if (!hasSource) {
    AppToast.info(
      context,
      'There was no resume text to read. Please fill in the form yourself.',
    );
    return const ResumeAutofillResult(consented: false);
  }
  if (!await askResumeAiConsent(context)) {
    if (context.mounted) {
      AppToast.info(
        context,
        'OK — the AI will not read your resume. Please fill in the form yourself.',
      );
    }
    return const ResumeAutofillResult(consented: false);
  }
  if (!context.mounted) return const ResumeAutofillResult(consented: true);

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
    // Saving the file and reading it are independent: run them together
    // instead of waiting for the upload before the AI starts.
    final reading = PesoAIEngine.generateProfile(
      artifacts: artifacts,
      rawText: rawText,
      persist: false,
    );
    final ready = beforeRead == null || await beforeRead();
    if (!ready) {
      // Do not leave the reading unhandled if the save failed.
      unawaited(reading.then<void>((_) {}, onError: (_) {}));
    }
    if (ready) {
      extracted = await reading;
      if (!resumeHasReadableFacts(extracted)) {
        problem =
            'We could not read details from your resume. It may be a scanned '
            'photo, a damaged file, or an empty page. Please fill in the form '
            'yourself.';
      }
    } else {
      problem = 'Your resume could not be prepared for reading. Please fill in '
          'the form yourself; you can try again later from your profile.';
    }
  } catch (error) {
    debugPrint('[AUTOFILL] Resume reading unavailable (${error.runtimeType}).');
    problem = 'The AI could not read your resume right now. Please fill in '
        'the form yourself; nothing was lost.';
  } finally {
    // Let the bar reach the end before the dialog closes.
    finished.value = true;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (navigator.canPop()) navigator.pop();
    finished.dispose();
  }

  if (problem != null) {
    if (context.mounted) AppToast.warning(context, problem);
    return ResumeAutofillResult(consented: true, extracted: extracted);
  }
  final autofill = buildNsrpAutofill(extracted, source: source);
  if (context.mounted) {
    AppToast.success(
      context,
      'Your resume was read. Fields filled by AI are marked in blue — check each one before saving.',
    );
  }
  return ResumeAutofillResult(
    consented: true,
    extracted: extracted,
    autofill: autofillHasValues(autofill) ? autofill : null,
  );
}

class _ResumeAiConsentDialog extends StatelessWidget {
  const _ResumeAiConsentDialog();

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
      key: const Key('resume-ai-consent-dialog'),
      title: const Text('Let AI read your resume?'),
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
                'Your resume will be read by Google Gemini through the PESO '
                'server to fill in your NSRP Form 1 (name, contact, address, '
                'education, skills and work experience).',
              ),
              point(
                Icons.lock_outline_rounded,
                'If your resume states your birthday, place of birth, sex, '
                'religion, height or civil status, these are also filled in. '
                'They are sensitive personal information under RA 10173 and '
                'are taken only when written on the resume, never guessed.',
              ),
              point(
                Icons.edit_note_rounded,
                'Nothing is saved yet. You will check and correct every '
                'AI-filled field before you save the form.',
              ),
              point(
                Icons.shield_outlined,
                'ID numbers (TIN, SSS, PhilHealth and similar) are not copied. '
                'You can say no and fill in the form yourself.',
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
          key: const Key('resume-ai-consent-allow'),
          label: 'Yes, read my resume',
          icon: Icons.auto_awesome_rounded,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// "Reading your resume" with a progress bar, the step being done and the
/// seconds so far. The AI does not report its own progress, so the bar is an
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
        ? 'Done! Filling in your NSRP form…'
        : seconds < 1.5
        ? 'Sending your resume securely…'
        : seconds < 12
        ? 'AI is reading your name, contact details, education and skills…'
        : 'Almost done. The AI is busy right now, please wait a little more…';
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
                      'Usually takes 2–10 seconds',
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
