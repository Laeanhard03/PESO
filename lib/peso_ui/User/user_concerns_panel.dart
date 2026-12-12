import 'dart:async';

import 'package:flutter/material.dart';

import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

typedef ConcernListLoader = Future<List<Map<String, dynamic>>> Function();
typedef ConcernSender =
    Future<Map<String, dynamic>> Function({
      required String topic,
      required String message,
      String jobTitle,
    });

/// What a job seeker can ask PESO about (same keys as the backend).
const Map<String, String> kConcernTopics = <String, String>{
  'job_match': 'No job match / job suggestions',
  'application': 'My job application',
  'peso_submission': 'Sending my application to PESO',
  'residency': 'Residency verification',
  'account': 'My account',
  'other': 'Other',
};

/// Settings → Help & Concerns: send a concern to PESO and see the replies.
/// The admin reads these in Job Concerns.
class UserConcernsPanel extends StatefulWidget {
  const UserConcernsPanel({super.key, this.loader, this.sender});

  final ConcernListLoader? loader;
  final ConcernSender? sender;

  @override
  State<UserConcernsPanel> createState() => _UserConcernsPanelState();
}

class _UserConcernsPanelState extends State<UserConcernsPanel> {
  List<Map<String, dynamic>> _concerns = const [];
  bool _loading = true;
  String? _error;

  ConcernListLoader get _load => widget.loader ?? PesoApiClient.listMyConcerns;
  ConcernSender get _send => widget.sender ?? PesoApiClient.sendConcern;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _load();
      if (!mounted) return;
      setState(() {
        _concerns = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PesoApiException
            ? error.message
            : 'Your concerns could not be loaded.';
      });
    }
  }

  Future<void> _openForm() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _ConcernForm(send: _send),
    );
    if (sent == true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Concern sent. PESO will reply here.'),
          ),
        );
      }
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'May tanong o problema? Send it to PESO Montalban. '
          'Their reply will show here and in your notifications.',
          style: TextStyle(color: context.pesoTextSecondary, height: 1.4),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('settings-send-concern'),
            onPressed: _openForm,
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('Send a concern'),
          ),
        ),
        const SizedBox(height: 14),
        if (_loading && _concerns.isEmpty)
          // Plain text, not a spinner: Settings must settle even offline.
          Text(
            'Loading your concerns…',
            style: TextStyle(color: context.pesoTextSecondary),
          )
        else if (_error != null && _concerns.isEmpty)
          Row(
            children: [
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(color: context.pesoTextSecondary),
                ),
              ),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          )
        else if (_concerns.isEmpty)
          Text(
            'You have not sent any concerns yet.',
            style: TextStyle(color: context.pesoTextSecondary),
          )
        else ...[
          Text(
            'My concerns',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: context.pesoTextPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (final concern in _concerns) _ConcernTile(concern: concern),
        ],
      ],
    );
  }
}

class _ConcernTile extends StatelessWidget {
  const _ConcernTile({required this.concern});

  final Map<String, dynamic> concern;

  @override
  Widget build(BuildContext context) {
    final resolved = concern['status'] == 'resolved';
    final reply = concern['reply']?.toString() ?? '';
    final date = DateTime.tryParse(concern['createdAt']?.toString() ?? '')?.toLocal();
    final job = concern['jobTitle']?.toString() ?? '';
    final success = PesoToneColors.of(context, PesoTone.success);
    return Container(
      key: ValueKey('user-concern-${concern['id']}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    concern['topicLabel']?.toString() ?? 'Concern',
                    if (job.isNotEmpty) job,
                  ].join(' · '),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: context.pesoTextPrimary,
                  ),
                ),
              ),
              PesoStatusChip(
                label: resolved
                    ? 'Resolved'
                    : reply.isNotEmpty
                    ? 'Replied'
                    : 'Waiting for PESO',
                tone: resolved || reply.isNotEmpty
                    ? PesoTone.success
                    : PesoTone.warning,
                dense: true,
              ),
            ],
          ),
          if (date != null)
            Text(
              '${date.month}/${date.day}/${date.year}',
              style: TextStyle(fontSize: 12, color: context.pesoTextSecondary),
            ),
          const SizedBox(height: 6),
          Text(concern['message']?.toString() ?? ''),
          if (reply.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: success.background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'PESO reply: $reply',
                style: TextStyle(color: success.foreground, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConcernForm extends StatefulWidget {
  const _ConcernForm({required this.send});

  final ConcernSender send;

  @override
  State<_ConcernForm> createState() => _ConcernFormState();
}

class _ConcernFormState extends State<_ConcernForm> {
  final _message = TextEditingController();
  final _job = TextEditingController();
  String? _topic;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    _job.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final message = _message.text.trim();
    if (_topic == null) {
      setState(() => _error = 'Choose what your concern is about.');
      return;
    }
    if (message.length < 10) {
      setState(() => _error = 'Please describe your concern in at least 10 characters.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.send(topic: _topic!, message: message, jobTitle: _job.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error is PesoApiException
            ? error.message
            : 'Your concern was not sent. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Send a concern to PESO'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('concern-topic'),
                initialValue: _topic,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'What is it about?',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final entry in kConcernTopics.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: _sending ? null : (v) => setState(() => _topic = v),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('concern-job'),
                controller: _job,
                enabled: !_sending,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Job title (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                key: const Key('concern-message'),
                controller: _message,
                enabled: !_sending,
                minLines: 4,
                maxLines: 8,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Your concern',
                  hintText: 'Isulat ang inyong tanong o problema.',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  key: const Key('concern-error'),
                  style: TextStyle(
                    color: PesoToneColors.of(context, PesoTone.danger).foreground,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('concern-submit'),
          onPressed: _sending ? null : _submit,
          icon: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded, size: 18),
          label: Text(_sending ? 'Sending…' : 'Send'),
        ),
      ],
    );
  }
}
