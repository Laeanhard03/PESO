import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../peso_services/applicant_draft_service.dart';
import '../../peso_services/peso_api_client.dart';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../peso_services/react_message_bridge.dart';
import '../../peso_services/workspace_webview_setup.dart';

/// Rebuilds a builder draft from a resume finished before the builder state
/// was saved. Each saved field carries the 1-based position of the text box
/// it came from, so those boxes are refilled and the rest keep the template.
/// Returns an empty map when there is nothing to restore.
@visibleForTesting
Map<String, dynamic> builderStateFromSavedFields(Map<String, dynamic> data) {
  final fields = data['fields'];
  if (fields is! List || fields.isEmpty) return <String, dynamic>{};
  final byIndex = <int, String>{};
  for (final raw in fields) {
    if (raw is! Map) continue;
    final index = raw['index'];
    final value = raw['value'];
    if (index is num && index >= 1 && index <= 400 && value is String) {
      byIndex[index.toInt() - 1] = value;
    }
  }
  if (byIndex.isEmpty) return <String, dynamic>{};
  final length = byIndex.keys.reduce((a, b) => a > b ? a : b) + 1;
  final essentials = data['applicantEssentials'];
  return <String, dynamic>{
    'draftUpdatedAt':
        data['completedAt']?.toString() ?? DateTime.utc(2000).toIso8601String(),
    'template': data['template']?.toString() ?? 'sally',
    'editedText': List<String?>.generate(length, (i) => byIndex[i]),
    if (essentials is Map)
      'applicantEssentials': Map<String, dynamic>.from(essentials),
  };
}

class ResumeBuilderWizard extends StatefulWidget {
  final ValueChanged<Map<String, dynamic>> onComplete;

  /// Registration values inherited by the resume builder. They are appended to
  /// the React workspace URL as query parameters so each template starts with
  /// the applicant's own name and contact details instead of sample text.
  final Map<String, String> initialValues;

  /// Career answers (education, experience, skills) the applicant already
  /// gave in the other editor, so they are pre-filled instead of asked twice.
  final Map<String, dynamic> knownEssentials;

  const ResumeBuilderWizard({
    super.key,
    required this.onComplete,
    this.initialValues = const <String, String>{},
    this.knownEssentials = const <String, dynamic>{},
  });

  @override
  State<ResumeBuilderWizard> createState() => _ResumeBuilderWizardState();
}

class _ResumeBuilderWizardState extends State<ResumeBuilderWizard> {
  late final WebViewController _controller;
  StreamSubscription<String>? _webMessageSubscription;
  bool _isLoading = true;
  bool _draftSyncRunning = false;
  Timer? _draftRetryTimer;
  String? _lastSyncedDraftAt;
  bool _builderFinished = false;
  // The page may say "ready" twice (React StrictMode in development). Only
  // one restore runs, so saved answers are not applied twice.
  bool _restoreStarted = false;
  Map<String, dynamic>? _nextDraft;
  final Color _primary = const Color(0xFF2E7D32);

  @override
  void initState() {
    super.initState();
    _controller = WebViewController();
    _draftRetryTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && !_builderFinished && !_draftSyncRunning) {
        unawaited(_retryEncryptedDraft());
      }
    });

    if (kIsWeb) {
      _webMessageSubscription = reactBridgeMessages.listen(
        _handleBridgePayload,
      );
      Future<void>.delayed(const Duration(milliseconds: 800), () {
        if (mounted) setState(() => _isLoading = false);
      });
    } else {
      _controller
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFFF8FAFC))
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              if (mounted) setState(() => _isLoading = false);
            },
          ),
        )
        ..addJavaScriptChannel(
          'FlutterBridge',
          onMessageReceived: (JavaScriptMessage message) =>
              _handleBridgePayload(message.message),
        );
      unawaited(
        configureWorkspaceWebView(
          _controller,
          contextOf: () => mounted ? context : null,
        ),
      );
    }

    _controller.loadRequest(_buildWorkspaceUri());
  }

  /// The React resume builder reads these inherited registration values from
  /// the query string; an empty map keeps the original plain URL.
  Uri _buildWorkspaceUri() {
    final query = <String, String>{};
    widget.initialValues.forEach((key, value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) query[key] = trimmed;
    });
    const configuredUrl = String.fromEnvironment(
      'PESO_NSRP_WORKSPACE_URL',
      defaultValue: '',
    );
    final configured = configuredUrl.trim();
    final workspace = configured.isEmpty
        ? Uri.parse('http://localhost:5173/')
        : Uri.base.resolve(configured);
    final workspacePath = workspace.path.endsWith('/')
        ? workspace.path.substring(0, workspace.path.length - 1)
        : workspace.path;
    final base = workspace.replace(
      path: '$workspacePath/resume',
      queryParameters: query.isEmpty ? null : query,
    );
    if (!const ['http', 'https'].contains(base.scheme) || base.host.isEmpty) {
      throw const FormatException('Invalid resume workspace URL.');
    }
    return base;
  }

  void _postToWorkspace(Map<String, dynamic> payload) {
    if (kIsWeb) {
      postReactWorkspaceMessage(payload);
    } else {
      final message = <String, dynamic>{'source': 'peso-flutter', ...payload};
      _controller.runJavaScript(
        'window.postMessage(${jsonEncode(jsonEncode(message))}, "*");',
      );
    }
  }

  Future<void> _restoreDraft() async {
    if (_restoreStarted) return;
    _restoreStarted = true;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) {
      // Still answer the page so it unlocks right away (no saved drafts).
      _postToWorkspace({
        'event': 'resume-prefill',
        'ownerUid': '',
        'formData': <String, dynamic>{},
        'knownEssentials': widget.knownEssentials,
      });
      return;
    }
    var remote = <String, dynamic>{};
    try {
      // The editor waits for this answer, so a slow server must not keep
      // it locked: fall back to the encrypted draft on this device.
      final response = await PesoApiClient.getProfile().timeout(
        const Duration(seconds: 4),
      );
      final profile = response['profile'];
      if (profile is Map && profile['resumeData'] is Map) {
        final data = profile['resumeData'] as Map;
        if (data['pendingDraft'] is Map) {
          remote = Map<String, dynamic>.from(data['pendingDraft'] as Map);
        } else if (data['builderState'] is Map) {
          // No unfinished draft: reopen the builder with the entries of the
          // last finished resume, so the applicant sees what they typed.
          remote = Map<String, dynamic>.from(data['builderState'] as Map);
        } else {
          remote = builderStateFromSavedFields(Map<String, dynamic>.from(data));
        }
      }
    } catch (_) {
      // An offline device may still have an encrypted draft.
    }
    Map<String, dynamic>? local;
    try {
      local = await ApplicantDraftService.read(uid, 'resume');
    } catch (error) {
      debugPrint('[RESUME] Local draft unavailable ($error).');
    }
    final chosen = ApplicantDraftService.newest(remote, local);
    if (!mounted || _builderFinished) return;
    _postToWorkspace({
      'event': 'resume-prefill',
      'ownerUid': uid,
      'formData': chosen,
      'knownEssentials': widget.knownEssentials,
    });
    if (local != null && local.isNotEmpty) {
      _nextDraft = chosen;
      if (!_draftSyncRunning) unawaited(_drainDrafts());
    }
  }

  Future<void> _retryEncryptedDraft() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    final local = await ApplicantDraftService.read(uid, 'resume');
    if (!mounted ||
        _builderFinished ||
        local == null ||
        local.isEmpty ||
        local['draftUpdatedAt'] == _lastSyncedDraftAt) {
      return;
    }
    _queueDraft(local);
  }

  void _queueDraft(Map<String, dynamic> draft) {
    if (_builderFinished) return;
    _nextDraft = draft;
    if (!_draftSyncRunning) unawaited(_drainDrafts());
  }

  Future<void> _drainDrafts() async {
    _draftSyncRunning = true;
    try {
      while (!_builderFinished && _nextDraft != null) {
        final draft = _nextDraft!;
        _nextDraft = null;
        final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
        _postToWorkspace({'event': 'draft-sync-status', 'state': 'Saving'});
        try {
          await ApplicantDraftService.write(uid, 'resume', draft);
        } catch (_) {
          _postToWorkspace({
            'event': 'draft-sync-status',
            'state': 'Sync Failed',
          });
          continue;
        }
        if (_builderFinished) break;
        try {
          await ApplicantDraftService.sync('resume', draft);
          _lastSyncedDraftAt = draft['draftUpdatedAt']?.toString();
          _postToWorkspace({'event': 'draft-sync-status', 'state': 'Saved'});
        } on PesoApiException catch (error) {
          _postToWorkspace({
            'event': 'draft-sync-status',
            'state': error.statusCode == 0 ? 'Offline Draft' : 'Sync Failed',
          });
        } catch (_) {
          _postToWorkspace({
            'event': 'draft-sync-status',
            'state': 'Sync Failed',
          });
        }
      }
    } finally {
      _draftSyncRunning = false;
    }
  }

  Future<bool> _confirmLeave() async {
    if (_builderFinished) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave resume builder?'),
        content: const Text('Your draft is saved automatically. You can continue editing later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave == true;
  }

  void _handleBridgePayload(String rawMessage) {
    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is Map &&
          decoded['status'] == 'ready' &&
          decoded['kind'] == 'resume_builder') {
        unawaited(_restoreDraft());
      } else if (decoded is Map &&
          decoded['status'] == 'draft' &&
          decoded['kind'] == 'resume_builder' &&
          decoded['formData'] is Map) {
        _queueDraft(Map<String, dynamic>.from(decoded['formData'] as Map));
      } else if (decoded is Map &&
          decoded['status'] == 'completed' &&
          decoded['kind'] == 'resume_builder') {
        // A second "completed" (double tap) must not save or pop twice.
        if (_builderFinished) return;
        _builderFinished = true;
        _nextDraft = null;
        // Do not discard the encrypted draft until the backend confirms that
        // the finished PDF AND form fields were persisted successfully.
        widget.onComplete(Map<String, dynamic>.from(decoded));
      }
    } catch (error) {
      debugPrint('[REACT BRIDGE] Ignored invalid resume payload: $error');
    }
  }

  @override
  void dispose() {
    _draftRetryTimer?.cancel();
    _webMessageSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(compact ? 6 : 8),
              decoration: BoxDecoration(
                color: _primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.auto_awesome_mosaic,
                color: _primary,
                size: compact ? 18 : 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Dynamic Resume Editor',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontWeight: FontWeight.w900,
                  fontSize: compact ? 14 : 18,
                ),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: Colors.grey.shade200, height: 1),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            Center(
              child: CircularProgressIndicator(color: _primary, strokeWidth: 3),
            ),
        ],
      ),
      ),
    );
  }
}
