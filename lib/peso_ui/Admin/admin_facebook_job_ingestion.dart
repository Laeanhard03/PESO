import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';
import 'package:url_launcher/url_launcher.dart';

import '../../peso_models/job_posting.dart';
import '../../peso_services/peso_api_client.dart';

class AdminFacebookJobIngestionSection extends StatefulWidget {
  const AdminFacebookJobIngestionSection({super.key});

  @override
  State<AdminFacebookJobIngestionSection> createState() =>
      AdminFacebookJobIngestionSectionState();
}

class AdminFacebookJobIngestionSectionState
    extends State<AdminFacebookJobIngestionSection> {
  static const green = Color(0xFF236349);
  static const ink = Color(0xFF17352B);
  static const muted = Color(0xFF52675D);

  final formKey = GlobalKey<FormState>();
  final pageNameController = TextEditingController();
  final pageIdController = TextEditingController();
  final postIdController = TextEditingController();
  final permalinkController = TextEditingController();
  final sourceTextController = TextEditingController();

  Map<String, dynamic> connection = {};
  List<Map<String, dynamic>> posts = [];
  String filter = 'all';
  bool loading = true;
  bool submitting = false;
  bool syncing = false;
  bool posterBusy = false;
  String? errorMessage;
  String? notice;

  @override
  void initState() {
    super.initState();
    loadQueue();
  }

  @override
  void dispose() {
    pageNameController.dispose();
    pageIdController.dispose();
    postIdController.dispose();
    permalinkController.dispose();
    sourceTextController.dispose();
    super.dispose();
  }

  Future<void> loadQueue({bool silent = false}) async {
    if (!mounted) return;
    setState(() {
      loading = !silent;
      errorMessage = null;
    });
    try {
      final results = await Future.wait([
        PesoApiClient.adminFacebookJobStatus(),
        PesoApiClient.adminListFacebookJobs(status: filter),
      ]);
      if (!mounted) return;
      setState(() {
        connection = Map<String, dynamic>.from(results[0]);
        final rawPosts = results[1]['posts'];
        posts = rawPosts is List
            ? rawPosts.whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      });
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        errorMessage = exception is PesoApiException
            ? exception.message
            : 'Could not load the Facebook intake queue.';
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> submitManualPost() async {
    if (submitting || !formKey.currentState!.validate()) return;
    setState(() {
      submitting = true;
      errorMessage = null;
      notice = null;
    });
    try {
      final result = await PesoApiClient.adminSubmitFacebookJob(
        pageName: pageNameController.text,
        pageId: pageIdController.text,
        postId: postIdController.text,
        permalink: permalinkController.text,
        sourceText: sourceTextController.text,
      );
      if (!mounted) return;
      setState(() {
        notice = result['existing'] == true
            ? 'This Facebook post is already in the intake queue.'
            : 'Facebook post saved for IT Admin review. No job was published.';
        permalinkController.clear();
        postIdController.clear();
        sourceTextController.clear();
      });
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        errorMessage = exception is PesoApiException
            ? exception.message
            : 'The Facebook post could not be added.';
      });
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> syncPageFeed() async {
    if (syncing || connection['metaPageSyncConfigured'] != true) return;
    setState(() {
      syncing = true;
      errorMessage = null;
      notice = null;
    });
    try {
      final result = await PesoApiClient.adminSyncFacebookJobs();
      if (!mounted) return;
      setState(() {
        notice = 'Page sync checked ${result['scanned'] ?? 0} posts: '
            '${result['added'] ?? 0} new, ${result['duplicates'] ?? 0} already known.'
            '${result['hasMore'] == true ? ' Run sync again to continue the next batch.' : ''}';
      });
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        errorMessage = exception is PesoApiException
            ? exception.message
            : 'Facebook Page sync failed.';
      });
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  Future<void> publishPost(Map<String, dynamic> post) async {
    final job = await showPublishDialog(post);
    if (job == null || !mounted) return;
    setState(() {
      errorMessage = null;
      notice = null;
    });
    try {
      await PesoApiClient.adminPublishFacebookJob(post['id'].toString(), job);
      if (!mounted) return;
      setState(() {
        notice = 'Job published to the existing JobKonek feed. The source link was retained.';
      });
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        errorMessage = exception is PesoApiException
            ? exception.message
            : 'The reviewed job could not be published.';
      });
    }
  }

  Future<void> rejectPost(Map<String, dynamic> post) async {
    final reason = await showRejectDialog();
    if (reason == null || !mounted) return;
    try {
      await PesoApiClient.adminRejectFacebookJob(
        post['id'].toString(),
        reason: reason,
      );
      if (!mounted) return;
      setState(() => notice =
          'Post marked as rejected. Its source evidence was retained.');
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        errorMessage = exception is PesoApiException
            ? exception.message
            : 'The Facebook post could not be rejected.';
      });
    }
  }

  String posterMimeType(String fileName) {
    final extension = fileName.toLowerCase().split('.').last;
    return switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'png' => 'image/png',
      _ => '',
    };
  }

  Future<void> attachPoster(Map<String, dynamic> post) async {
    if (posterBusy) return;
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (selected == null || selected.files.isEmpty) return;
    final file = selected.files.first;
    final bytes = file.bytes;
    final mimeType = posterMimeType(file.name);
    if (bytes == null || bytes.isEmpty) {
      setState(() => errorMessage = 'Could not read the selected poster image.');
      return;
    }
    if (bytes.length > 5 * 1024 * 1024) {
      setState(() => errorMessage = 'Poster images must be 5 MB or smaller.');
      return;
    }
    if (mimeType.isEmpty) {
      setState(() => errorMessage = 'Choose a JPG, PNG or WEBP poster image.');
      return;
    }
    setState(() {
      posterBusy = true;
      errorMessage = null;
      notice = null;
    });
    try {
      final result = await PesoApiClient.adminUploadFacebookPoster(
        post['id'].toString(),
        fileName: file.name,
        mimeType: mimeType,
        bytes: bytes,
      );
      if (!mounted) return;
      setState(() {
        notice = 'Poster uploaded. OCR status: ${result['ocrStatus'] ?? result['record']?['posterImage']?['ocrStatus'] ?? 'unknown'}. Please verify the extracted text.';
      });
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() => errorMessage = exception is PesoApiException
          ? exception.message
          : 'The Facebook poster could not be uploaded.');
    } finally {
      if (mounted) setState(() => posterBusy = false);
    }
  }

  Future<void> previewPoster(Map<String, dynamic> post) async {
    if (posterBusy) return;
    try {
      final bytes = await PesoApiClient.adminReadFacebookPoster(
        post['id'].toString(),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              InteractiveViewer(
                child: Image.memory(Uint8List.fromList(bytes), fit: BoxFit.contain),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: IconButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  tooltip: 'Close poster preview',
                  style: IconButton.styleFrom(backgroundColor: Colors.white),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (exception) {
      if (!mounted) return;
      setState(() => errorMessage = exception is PesoApiException
          ? exception.message
          : 'The saved poster could not be opened.');
    }
  }

  Future<void> retryPosterOcr(Map<String, dynamic> post) async {
    if (posterBusy) return;
    setState(() {
      posterBusy = true;
      errorMessage = null;
      notice = null;
    });
    try {
      final result = await PesoApiClient.adminReprocessFacebookPosterOcr(
        post['id'].toString(),
      );
      if (!mounted) return;
      setState(() => notice =
          'Poster OCR retried. Current status: ${result['record']?['posterImage']?['ocrStatus'] ?? 'updated'}. Verify the transcription before using it.');
      await loadQueue(silent: true);
    } catch (exception) {
      if (!mounted) return;
      setState(() => errorMessage = exception is PesoApiException
          ? exception.message
          : 'Poster OCR could not be retried.');
    } finally {
      if (mounted) setState(() => posterBusy = false);
    }
  }
  Future<void> openSource(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        setState(() => errorMessage = 'Could not open the Facebook source link.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 620;
    final pageSyncConfigured = connection['metaPageSyncConfigured'] == true;

    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Facebook Job Intake',
                style: TextStyle(
                  color: ink,
                  fontSize: compact ? 24 : 30,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Bring public job announcements from Facebook Pages into the JobKonek review queue. '
                'Every post stays private to IT Admin until its details are checked and deliberately published.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 20),
              buildConnectionCard(pageSyncConfigured),
              const SizedBox(height: 18),
              buildManualForm(compact),
              const SizedBox(height: 26),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Incoming Facebook posts',
                      style: TextStyle(
                        color: ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: loading ? null : loadQueue,
                    tooltip: 'Refresh intake queue',
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: filter,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Queue status',
                  prefixIcon: Icon(Icons.filter_list),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All posts')),
                  DropdownMenuItem(value: 'awaiting_review', child: Text('Awaiting review')),
                  DropdownMenuItem(value: 'published', child: Text('Published')),
                  DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => filter = value);
                  loadQueue();
                },
              ),
              const SizedBox(height: 14),
              if (loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: CircularProgressIndicator(color: green),
                  ),
                )
              else if (posts.isEmpty)
                buildEmptyQueue()
              else
                ...posts.map(buildPostCard),
              if (errorMessage != null)
                buildMessage(errorMessage!, isError: true),
              if (notice != null) buildMessage(notice!),
            ],
          ),
        ),
      ),
    );
  }
  Widget buildConnectionCard(bool pageSyncConfigured) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE9E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.public, color: green, size: 27),
            const SizedBox(width: 10),
            const Expanded(child: Text(
              'Official Facebook Page connection',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ink),
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: pageSyncConfigured ? const Color(0xFFE8F5EC) : const Color(0xFFFFF4E5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                pageSyncConfigured ? 'Token configured' : 'Not configured',
                style: TextStyle(fontWeight: FontWeight.w700,
                  color: pageSyncConfigured ? green : const Color(0xFF946200)),
              ),
            ),
          ]),
          const SizedBox(height: 9),
          Text(
            pageSyncConfigured
                ? 'Page: ${connection['pageName'] ?? connection['pageId'] ?? 'Configured Page'} '
                  '(Graph ${connection['graphApiVersion'] ?? ''}). The token is configured; first sync verifies Page access. Imported posts only enter this review queue.'
                : 'Manual post submission works now. To enable Page sync, configure the authorized Page ID and Page access token in the server environment. The token is never sent to Flutter.',
            style: const TextStyle(color: muted, height: 1.45),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: !pageSyncConfigured || syncing ? null : syncPageFeed,
              icon: syncing
                  ? const SizedBox(width: 17, height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              label: Text(syncing ? 'Syncing Page...' : 'Sync Facebook Page'),
              style: FilledButton.styleFrom(backgroundColor: green),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildManualForm(bool compact) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 16 : 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE9E1)),
      ),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Submit a Facebook post manually',
              style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            const Text(
              'Use this fallback when Meta API access is not available. Copy the post text and paste its public permalink. Do not submit private-group content without permission.',
              style: TextStyle(color: muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: pageNameController,
              maxLength: 180,
              decoration: const InputDecoration(
                labelText: 'Facebook Page name',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
              validator: (value) => (value ?? '').trim().isEmpty
                  ? 'Enter the source Page name.' : null,
            ),
            TextFormField(
              controller: pageIdController,
              maxLength: 128,
              decoration: const InputDecoration(
                labelText: 'Page ID (optional)', prefixIcon: Icon(Icons.tag)),
            ),
            TextFormField(
              controller: postIdController,
              maxLength: 180,
              decoration: const InputDecoration(
                labelText: 'Post ID (optional)', prefixIcon: Icon(Icons.numbers)),
            ),
            TextFormField(
              controller: permalinkController,
              keyboardType: TextInputType.url,
              maxLines: compact ? 2 : 1,
              decoration: const InputDecoration(
                labelText: 'Public Facebook post permalink',
                hintText: 'https://www.facebook.com/...',
                prefixIcon: Icon(Icons.link),
              ),
              validator: (value) {
                final uri = Uri.tryParse((value ?? '').trim());
                const hosts = {
                  'facebook.com', 'www.facebook.com', 'm.facebook.com',
                  'web.facebook.com', 'mbasic.facebook.com', 'fb.watch',
                };
                return uri == null || uri.scheme != 'https' ||
                        !hosts.contains(uri.host.toLowerCase()) || uri.path == '/'
                    ? 'Enter a public HTTPS Facebook post link.' : null;
              },
            ),
            TextFormField(
              controller: sourceTextController,
              minLines: 4, maxLines: 8, maxLength: 30000,
              decoration: const InputDecoration(
                labelText: 'Original Facebook post text',
                hintText: 'Paste the complete announcement text here...',
                alignLabelWithHint: true,
                prefixIcon: Icon(Icons.article_outlined),
              ),
              validator: (value) => (value ?? '').trim().length < 10
                  ? 'Paste enough of the original post to review it.' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: submitting ? null : submitManualPost,
                icon: submitting
                    ? const SizedBox(width: 17, height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add_link),
                label: Text(submitting ? 'Adding post...' : 'Add to review queue'),
                style: FilledButton.styleFrom(backgroundColor: green),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildPostCard(Map<String, dynamic> post) {
    final status = post['status']?.toString() ?? 'awaiting_review';
    final awaiting = status == 'awaiting_review';
    final posterRaw = post['posterImage'];
    final poster = posterRaw is Map ? Map<String, dynamic>.from(posterRaw) : null;
    final statusColor = status == 'published'
        ? green
        : status == 'rejected'
            ? const Color(0xFF9A3F3F)
            : const Color(0xFF946200);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFDCE9E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.public, color: green),
              const SizedBox(width: 9),
              Expanded(child: Text(
                post['pageName']?.toString() ?? 'Facebook Page',
                style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
              )),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status.replaceAll('_', ' ').toUpperCase(),
                  style: TextStyle(fontSize: 10, letterSpacing: .3,
                    fontWeight: FontWeight.w800, color: statusColor),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(post['sourceText']?.toString() ?? '',
              maxLines: 5, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted, height: 1.45)),
            if (poster != null) buildPosterPanel(post, poster, awaiting),
            if (awaiting)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: posterBusy ? null : () => attachPoster(post),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: Text(poster == null ? 'Attach job poster image' : 'Replace job poster image'),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (post['postedAt'] != null)
                  Text('Posted: ${post['postedAt']}',
                    style: const TextStyle(fontSize: 11, color: muted)),
                Text('Received: ${post['createdAt'] ?? 'Unknown'}',
                  style: const TextStyle(fontSize: 11, color: muted)),
                Text(
                  post['intakeMethod'] == 'meta_page_feed'
                      ? 'Official Page sync' : 'Manual submission',
                  style: const TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => openSource(post['permalink']?.toString() ?? ''),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open original Facebook post'),
            ),
            if (awaiting)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => publishPost(post),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Review & publish job'),
                    style: FilledButton.styleFrom(backgroundColor: green),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => rejectPost(post),
                    icon: const Icon(Icons.archive_outlined),
                    label: const Text('Reject post'),
                  ),
                ],
              ),
            if (status == 'published' && post['publishedJobId'] != null)
              Text('Published job ID: ${post['publishedJobId']}',
                style: const TextStyle(fontSize: 11, color: muted)),
            if (status == 'rejected' && post['rejectionReason'] != null)
              Text('Reason: ${post['rejectionReason']}',
                style: const TextStyle(fontSize: 12, color: muted)),
          ],
        ),
      ),
    );
  }

  Widget buildPosterPanel(
    Map<String, dynamic> post,
    Map<String, dynamic> poster,
    bool awaiting,
  ) {
    final ocrStatus = poster['ocrStatus']?.toString() ?? 'pending';
    final text = poster['ocrText']?.toString() ?? '';
    final confidence = poster['ocrConfidence'];
    final statusColor = ocrStatus == 'readable'
        ? green
        : const Color(0xFF946200);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F8F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDCE9E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.image_outlined, color: green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  poster['fileName']?.toString() ?? 'Facebook job poster',
                  style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                ocrStatus.replaceAll('_', ' ').toUpperCase(),
                style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          if (confidence is num)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'OCR confidence: ${confidence.toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 11, color: muted),
              ),
            ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Extracted poster text — unverified evidence',
              style: TextStyle(fontSize: 12, color: ink, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(text, maxLines: 8, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted, height: 1.4)),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'No reliable text was extracted. You can retry OCR or read the original image.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => previewPoster(post),
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('View original poster'),
              ),
              if (awaiting)
                TextButton.icon(
                  onPressed: posterBusy ? null : () => retryPosterOcr(post),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Retry OCR'),
                ),
            ],
          ),
        ],
      ),
    );
  }
  Widget buildEmptyQueue() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE9E1)),
      ),
      child: const Column(
        children: [
          Icon(Icons.inbox_outlined, size: 34, color: muted),
          SizedBox(height: 8),
          Text('No Facebook posts in this queue',
            style: TextStyle(color: ink, fontWeight: FontWeight.w800)),
          SizedBox(height: 4),
          Text('Submit a post above or sync the configured Page.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted)),
        ],
      ),
    );
  }

  Widget buildMessage(String value, {bool isError = false}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isError ? const Color(0xFFFFEEEE) : const Color(0xFFE8F5EC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        value,
        style: TextStyle(
          color: isError ? Colors.red.shade800 : green,
          height: 1.4,
        ),
      ),
    );
  }

  Future<Map<String, dynamic>?> showPublishDialog(
    Map<String, dynamic> post,
  ) async {
    final jobFormKey = GlobalKey<FormState>();
    final titleController = TextEditingController();
    final companyController = TextEditingController();
    final locationController = TextEditingController();
    final salaryController = TextEditingController();
    final employmentController = TextEditingController();
    final sourcePostText = post['sourceText']?.toString() ?? '';
    final poster = post['posterImage'] is Map
        ? Map<String, dynamic>.from(post['posterImage'] as Map)
        : null;
    final posterText = poster?['ocrText']?.toString().trim() ?? '';
    final sourceText = [
      if (sourcePostText.isNotEmpty) 'ORIGINAL FACEBOOK POST:\n$sourcePostText',
      if (posterText.isNotEmpty)
        'POSTER IMAGE OCR (UNVERIFIED; CHECK AGAINST THE ORIGINAL IMAGE):\n$posterText',
    ].where((value) => value.trim().isNotEmpty).join('\n\n');
    final descriptionController = TextEditingController();
    final requirementsController = TextEditingController();
    final vacanciesController = TextEditingController(text: '1');
    var category = PesoJobCategories.walkInApplication;
    DateTime? recruitmentStart;
    DateTime? recruitmentEnd;

    Widget field(
      String label,
      TextEditingController controller, {
      int lines = 1,
      int maxLength = 500,
      bool required = true,
      TextInputType? keyboardType,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          controller: controller,
          minLines: lines,
          maxLines: lines,
          maxLength: maxLength,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            labelText: label,
            alignLabelWithHint: lines > 1,
          ),
          validator: (value) => required && (value ?? '').trim().isEmpty
              ? 'Enter $label.'
              : null,
        ),
      );
    }

    String formatDate(DateTime? date) {
      if (date == null) return 'Choose date';
      return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }

    try {
      return await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Review Facebook vacancy'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Form(
                  key: jobFormKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Compare every field with the original Facebook post and attached poster. The post text and OCR transcription are evidence only; verify them against the original image before entering job details.',
                        style: TextStyle(color: muted, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      if (sourceText.isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F8F5),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFDCE9E1)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Source evidence — not a verified job description',
                                style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                sourceText,
                                style: const TextStyle(color: muted, height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      field('Job title', titleController, maxLength: 160),
                      field('Employer / company', companyController, maxLength: 160),
                      field('Work location', locationController, maxLength: 240),
                      field('Salary / compensation', salaryController, maxLength: 120),
                      field('Employment type', employmentController, maxLength: 80),
                      field('Job description', descriptionController,
                        lines: 5, maxLength: 12000),
                      field('Requirements (one per line)', requirementsController,
                        lines: 3, maxLength: 5000, required: false),
                      field('Number of vacancies', vacanciesController,
                        maxLength: 6, keyboardType: TextInputType.number),
                      DropdownButtonFormField<String>(
                        initialValue: category,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Job category'),
                        items: PesoJobCategories.choices.map((value) {
                          return DropdownMenuItem(
                            value: value,
                            child: Text(PesoJobCategories.labelWithShortName(value)),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) setDialogState(() => category = value);
                        },
                      ),
                      if (category == PesoJobCategories.localRecruitmentActivity) ...[
                        const SizedBox(height: 12),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Recruitment dates (Philippine time)',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: dialogContext,
                                    initialDate: recruitmentStart ?? DateTime.now(),
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2100),
                                  );
                                  if (picked != null) {
                                    setDialogState(() => recruitmentStart = picked);
                                  }
                                },
                                icon: const Icon(Icons.event),
                                label: Text('Start: ${formatDate(recruitmentStart)}'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: dialogContext,
                                    initialDate: recruitmentEnd ??
                                        recruitmentStart ?? DateTime.now(),
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2100),
                                  );
                                  if (picked != null) {
                                    setDialogState(() => recruitmentEnd = picked);
                                  }
                                },
                                icon: const Icon(Icons.event_available),
                                label: Text('End: ${formatDate(recruitmentEnd)}'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!jobFormKey.currentState!.validate()) return;
                  final vacancyCount = int.tryParse(vacanciesController.text.trim());
                  if (vacancyCount == null ||
                      vacancyCount < 1 || vacancyCount > 100000) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Enter a positive whole number of vacancies.'),
                      ),
                    );
                    return;
                  }
                  if (category == PesoJobCategories.localRecruitmentActivity &&
                      (recruitmentStart == null || recruitmentEnd == null ||
                       recruitmentEnd!.isBefore(recruitmentStart!))) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Choose valid recruitment start and end dates.'),
                      ),
                    );
                    return;
                  }

                  String isoDate(DateTime date) {
                    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                  }

                  Navigator.pop(dialogContext, <String, dynamic>{
                    'title': titleController.text.trim(),
                    'company': companyController.text.trim(),
                    'location': locationController.text.trim(),
                    'salary': salaryController.text.trim(),
                    'employmentType': employmentController.text.trim(),
                    'description': descriptionController.text.trim(),
                    'requirements': requirementsController.text
                        .split(RegExp(r'[\r\n,]+'))
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toList(),
                    'vacancies': vacancyCount,
                    'category': category,
                    if (category == PesoJobCategories.localRecruitmentActivity) ...{
                      'recruitmentDate': isoDate(recruitmentStart!),
                      'recruitmentEndDate': isoDate(recruitmentEnd!),
                    },
                  });
                },
                style: FilledButton.styleFrom(backgroundColor: green),
                child: const Text('Publish to JobKonek'),
              ),
            ],
          ),
        ),
      );
    } finally {
      titleController.dispose();
      companyController.dispose();
      locationController.dispose();
      salaryController.dispose();
      employmentController.dispose();
      descriptionController.dispose();
      requirementsController.dispose();
      vacanciesController.dispose();
    }
  }

  Future<String?> showRejectDialog() async {
    final reasonController = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reject this Facebook post?'),
          content: TextField(
            controller: reasonController,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'e.g. Not a job vacancy, expired, or unverifiable',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, reasonController.text.trim()),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF9A3F3F),
              ),
              child: const Text('Reject post'),
            ),
          ],
        ),
      );
    } finally {
      reasonController.dispose();
    }
  }
}
