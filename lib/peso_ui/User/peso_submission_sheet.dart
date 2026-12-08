import 'dart:async';

import 'package:flutter/material.dart';

import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import 'profile_document_dialog.dart';

/// "Send Application to PESO": the job seeker previews their own Resume PDF,
/// PESO Form PDF and the email, then confirms. The server sends it once.
/// The same screen runs on the website and in the Android app.

const _statuses = <String>{'not_sent', 'sending', 'sent', 'failed'};

String pesoSubmissionStatusOf(Map<String, dynamic> application) {
  final raw = application['pesoSubmission'];
  final status = raw is Map ? raw['status']?.toString() ?? '' : '';
  return _statuses.contains(status) ? status : 'not_sent';
}

String pesoSubmissionLabel(String status) => switch (status) {
  'sending' => 'Sending to PESO…',
  'sent' => 'Sent to PESO',
  'failed' => 'Not sent — try again',
  _ => 'Not yet sent to PESO',
};

PesoTone pesoSubmissionTone(String status) => switch (status) {
  'sending' => PesoTone.info,
  'sent' => PesoTone.success,
  'failed' => PesoTone.danger,
  _ => PesoTone.neutral,
};

String pesoSubmissionDate(Object? value) {
  final parsed = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (parsed == null) return '';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
  final minute = parsed.minute.toString().padLeft(2, '0');
  final half = parsed.hour < 12 ? 'AM' : 'PM';
  return '${months[parsed.month - 1]} ${parsed.day}, ${parsed.year} $hour:$minute $half';
}

/// The status line and button shown on each application in Outcomes.
class PesoSubmissionRow extends StatelessWidget {
  const PesoSubmissionRow({
    super.key,
    required this.application,
    required this.onOpen,
    this.compact = false,
  });

  final Map<String, dynamic> application;
  final VoidCallback? onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final id = application['id']?.toString() ?? '';
    final status = pesoSubmissionStatusOf(application);
    final saved = application['pesoSubmission'];
    final sentAt = saved is Map ? pesoSubmissionDate(saved['sentAt']) : '';
    final button = switch (status) {
      'sent' => 'View sent email',
      'failed' => 'Try again',
      'sending' => 'View status',
      _ => 'Send Application to PESO',
    };
    final chip = PesoStatusChip(
      key: ValueKey('peso-send-status-$id'),
      label: pesoSubmissionLabel(status),
      tone: pesoSubmissionTone(status),
      dense: true,
    );
    final action = status == 'not_sent' || status == 'failed'
        ? FilledButton.icon(
            key: ValueKey('peso-send-open-$id'),
            onPressed: onOpen,
            icon: const Icon(Icons.send_rounded, size: 16),
            label: Text(button),
          )
        : OutlinedButton(
            key: ValueKey('peso-send-open-$id'),
            onPressed: onOpen,
            child: Text(button),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 420;
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            chip,
            if (sentAt.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Sent $sentAt',
                style: TextStyle(
                  color: context.pesoTextSecondary,
                  fontSize: compact ? 11.5 : 12,
                ),
              ),
            ],
          ],
        );
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [info, const SizedBox(height: 8), action],
          );
        }
        return Row(
          children: [
            Expanded(child: info),
            const SizedBox(width: 8),
            action,
          ],
        );
      },
    );
  }
}

typedef PesoSubmissionLoader =
    Future<Map<String, dynamic>> Function(String applicationId);

/// Opens the preview. Returns true when the saved status may have changed.
Future<bool> showPesoSubmissionSheet(
  BuildContext context, {
  required Map<String, dynamic> application,
  VoidCallback? onFixResume,
  VoidCallback? onFixNsrp,
  VoidCallback? onFixAccount,
  PesoSubmissionLoader? loader,
  PesoSubmissionLoader? sender,
}) async {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  final sheet = PesoSubmissionSheet(
    application: application,
    loader: loader ?? PesoApiClient.getPesoSubmission,
    sender: sender ?? PesoApiClient.sendPesoSubmission,
  );
  final result = await showDialog<Object?>(
    context: context,
    barrierDismissible: false,
    builder: (_) => wide
        ? Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680, maxHeight: 820),
              child: sheet,
            ),
          )
        : Dialog.fullscreen(child: sheet),
  );
  // The sheet pops with the part to fix, so the editor opens on a clean stack.
  switch (result) {
    case 'resume':
      onFixResume?.call();
    case 'nsrp':
      onFixNsrp?.call();
    case 'settings':
      onFixAccount?.call();
  }
  return result == true || result is String;
}

class PesoSubmissionSheet extends StatefulWidget {
  const PesoSubmissionSheet({
    super.key,
    required this.application,
    required this.loader,
    required this.sender,
  });

  final Map<String, dynamic> application;
  final PesoSubmissionLoader loader;
  final PesoSubmissionLoader sender;

  @override
  State<PesoSubmissionSheet> createState() => _PesoSubmissionSheetState();
}

class _PesoSubmissionSheetState extends State<PesoSubmissionSheet> {
  Map<String, dynamic>? _data;
  String? _loadError;
  String? _sendError;
  bool _loading = true;
  bool _sending = false;
  bool _changed = false;

  String get _id => widget.application['id']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await widget.loader(_id);
      if (!mounted) return;
      setState(() => _data = data);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error is PesoApiException
            ? error.message
            : 'We could not prepare your application. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> get _submission {
    final raw = _data?['submission'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  String get _status {
    final status = _submission['status']?.toString() ?? '';
    return _statuses.contains(status) ? status : 'not_sent';
  }

  List<Map<String, dynamic>> _list(String key) {
    final raw = _data?[key];
    return raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const [];
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final result = await widget.sender(_id);
      _changed = true;
      if (!mounted) return;
      setState(() {
        _data = {...?_data, 'submission': result['submission']};
      });
    } catch (error) {
      _changed = true;
      if (!mounted) return;
      final details = error is PesoApiException
          ? error.details
          : const <String, dynamic>{};
      setState(() {
        _sendError = error is PesoApiException
            ? error.message
            : 'Your application could not be sent. Please try again.';
        if (details['submission'] is Map) {
          _data = {...?_data, 'submission': details['submission']};
        }
        if (details['problems'] is List) {
          _data = {...?_data, 'problems': details['problems'], 'ready': false};
        }
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _preview(Map<String, dynamic> attachment) => showDialog<void>(
    context: context,
    builder: (_) => ProfileDocumentDialog(
      artifact: {
        'id': attachment['artifactId'],
        'fileName': attachment['fileName'],
        'mimeType': 'application/pdf',
        'category': attachment['kind'],
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = widget.application['jobTitle']?.toString().trim();
    return Scaffold(
      backgroundColor: context.pesoSurface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Send Application to PESO'),
        actions: [
          IconButton(
            key: const Key('peso-send-close'),
            tooltip: 'Close',
            onPressed: _sending
                ? null
                : () => Navigator.of(context).pop(_changed),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? _message(
                icon: Icons.error_outline_rounded,
                text: _loadError!,
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('Try again'),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Text(
                    title == null || title.isEmpty ? 'Saved job' : title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PesoStatusChip(
                      key: const Key('peso-send-sheet-status'),
                      label: pesoSubmissionLabel(_status),
                      tone: pesoSubmissionTone(_status),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ..._statusNotes(),
                  ..._problems(),
                  _section('Attachments'),
                  ..._attachments(),
                  const SizedBox(height: 8),
                  _section('Email preview'),
                  _emailPreview(),
                ],
              ),
      ),
      bottomNavigationBar: _loading || _loadError != null
          ? null
          : SafeArea(child: _bottomBar()),
    );
  }

  List<Widget> _statusNotes() {
    final notes = <Widget>[];
    if (_status == 'sent') {
      notes.add(
        _banner(
          key: const Key('peso-send-sent-note'),
          tone: PesoTone.success,
          icon: Icons.mark_email_read_outlined,
          text:
              'Sent to PESO Montalban on ${pesoSubmissionDate(_submission['sentAt'])}. '
              'PESO can reply to your account email.',
        ),
      );
    }
    final error = _sendError ??
        (_status == 'failed' ? _submission['errorMessage']?.toString() : null);
    if (error != null && error.isNotEmpty && _status != 'sent') {
      notes.add(
        _banner(
          key: const Key('peso-send-error'),
          tone: PesoTone.danger,
          icon: Icons.error_outline_rounded,
          text: error,
        ),
      );
    }
    if (_data?['configured'] == false && _status != 'sent') {
      notes.add(
        _banner(
          tone: PesoTone.warning,
          icon: Icons.schedule_rounded,
          text:
              'Sending to PESO is not available yet. Please try again later.',
        ),
      );
    }
    return notes;
  }

  List<Widget> _problems() {
    final problems = _list('problems');
    if (problems.isEmpty || _status == 'sent') return const [];
    return [
      _banner(
        key: const Key('peso-send-problems'),
        tone: PesoTone.warning,
        icon: Icons.assignment_late_outlined,
        text: 'Finish these first. Send stays off until they are done.',
        children: [
          for (final problem in problems)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.circle, size: 7),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(problem['message']?.toString() ?? '')),
                  const SizedBox(width: 8),
                  TextButton(
                    key: ValueKey('peso-send-fix-${problem['code']}'),
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(problem['target']?.toString() ?? 'nsrp'),
                    child: Text(switch (problem['target']?.toString()) {
                      'resume' => 'Open Resume',
                      'settings' => 'Open Settings',
                      _ => 'Open PESO Form',
                    }),
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _attachments() {
    final attachments = _list('attachments');
    if (attachments.isEmpty) {
      return [
        Text(
          'No PDF is ready to attach yet.',
          style: TextStyle(color: context.pesoTextSecondary),
        ),
      ];
    }
    return [
      for (final item in attachments)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(
              item['fileName']?.toString() ?? 'document.pdf',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(item['label']?.toString() ?? ''),
            trailing: TextButton(
              key: ValueKey('peso-send-preview-${item['kind']}'),
              onPressed: () => unawaited(_preview(item)),
              child: const Text('Preview'),
            ),
          ),
        ),
    ];
  }

  Widget _emailPreview() {
    final preview = _data?['preview'] is Map
        ? Map<String, dynamic>.from(_data!['preview'] as Map)
        : const <String, dynamic>{};
    // After sending, show what was saved as sent.
    final subject = _status == 'sent' &&
            (_submission['subject']?.toString().isNotEmpty ?? false)
        ? _submission['subject'].toString()
        : preview['subject']?.toString() ?? '';
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
    return Container(
      key: const Key('peso-send-email-preview'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('From', preview['from']?.toString() ?? ''),
          line('Reply-To', preview['replyTo']?.toString() ?? ''),
          line('To', preview['to']?.toString() ?? ''),
          line('Subject', subject),
          Divider(color: context.pesoBorder),
          SelectableText(
            preview['text']?.toString() ?? '',
            style: const TextStyle(fontSize: 13.5, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final ready = _data?['ready'] == true && _data?['configured'] != false;
    final canSend =
        ready && !_sending && (_status == 'not_sent' || _status == 'failed');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        border: Border(top: BorderSide(color: context.pesoBorder)),
      ),
      child: _status == 'sent'
          ? OutlinedButton(
              onPressed: () => Navigator.of(context).pop(_changed),
              child: const Text('Done'),
            )
          : FilledButton.icon(
              key: const Key('peso-send-confirm'),
              onPressed: canSend ? _send : null,
              icon: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(
                _sending
                    ? 'Sending…'
                    : _status == 'failed'
                    ? 'Try again: Confirm and Send'
                    : 'Confirm and Send',
              ),
            ),
    );
  }

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    ),
  );

  Widget _banner({
    Key? key,
    required PesoTone tone,
    required IconData icon,
    required String text,
    List<Widget> children = const [],
  }) {
    final colors = PesoToneColors.of(context, tone);
    return Container(
      key: key,
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.foreground),
        child: IconTheme.merge(
          data: IconThemeData(color: colors.foreground),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String text,
    required Widget action,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          action,
        ],
      ),
    ),
  );
}
