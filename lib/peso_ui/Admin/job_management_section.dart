import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../../peso_services/app_toast.dart';

import '../../peso_models/job_posting.dart';
import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// Admin job postings persisted through the protected MongoDB API.
class JobManagementSection extends StatefulWidget {
  const JobManagementSection({super.key});

  @override
  State<JobManagementSection> createState() => _JobManagementSectionState();
}

class _JobManagementSectionState extends State<JobManagementSection> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _company = TextEditingController();
  final _location = TextEditingController(text: 'Rodriguez, Rizal');
  final _salary = TextEditingController();
  final _employmentType = TextEditingController(text: 'Full-time');
  final _description = TextEditingController();
  final _requirements = TextEditingController();
  final _vacancies = TextEditingController(text: '1');
  final _logoUrl = TextEditingController();
  final _imageUrl = TextEditingController();
  final _recruitmentDate = TextEditingController();
  final _recruitmentEndDate = TextEditingController();

  String _category = PesoJobCategories.walkInApplication;
  List<Map<String, dynamic>> _jobs = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _saving = false;
  bool _uploadingImage = false;
  bool _loadingMore = false;
  String? _nextPageToken;
  int _visibleJobs = 24;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now().toUtc().add(const Duration(hours: 8));
    _recruitmentDate.text = _dateOnly(today);
    _recruitmentEndDate.text = _dateOnly(today);
    _loadJobs();
  }

  @override
  void dispose() {
    _title.dispose();
    _company.dispose();
    _location.dispose();
    _salary.dispose();
    _employmentType.dispose();
    _description.dispose();
    _requirements.dispose();
    _vacancies.dispose();
    _logoUrl.dispose();
    _imageUrl.dispose();
    _recruitmentDate.dispose();
    _recruitmentEndDate.dispose();
    super.dispose();
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<void> _pickRecruitmentDay(TextEditingController controller) async {
    final current = DateTime.tryParse(controller.text) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1095)),
      helpText: 'Choose recruitment day (Philippine time)',
    );
    if (selected != null && mounted) {
      setState(() => controller.text = _dateOnly(selected));
    }
  }

  Future<void> _loadJobs() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final response = await PesoApiClient.adminListJobs(limit: 100);
      final rows = response['jobs'];
      if (rows is! List) {
        throw const FormatException('Invalid saved jobs response');
      }
      if (!mounted) return;
      setState(() {
        _jobs = rows
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _nextPageToken = response['nextPageToken']?.toString();
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _loadError = error is PesoApiException
            ? error.message
            : 'Could not load saved job postings.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMoreJobs() async {
    final token = _nextPageToken;
    if (!mounted || _loading || _loadingMore || token == null) return;
    setState(() => _loadingMore = true);
    try {
      final response = await PesoApiClient.adminListJobs(
        limit: 100,
        pageToken: token,
      );
      final rows = response['jobs'];
      if (rows is! List) {
        throw const FormatException('Invalid saved jobs response');
      }
      if (!mounted) return;
      final known = _jobs.map((item) => item['id']?.toString()).toSet();
      setState(() {
        _jobs.addAll(
          rows
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .where((item) => known.add(item['id']?.toString())),
        );
        _nextPageToken = response['nextPageToken']?.toString();
      });
    } catch (_) {
      if (mounted) _notice('Could not load more saved jobs.', isError: true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _createJob() async {
    if (_saving || _uploadingImage || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final response = await PesoApiClient.adminCreateJob(<String, dynamic>{
        'title': _title.text.trim(),
        'company': _company.text.trim(),
        'location': _location.text.trim(),
        'salary': _salary.text.trim(),
        'employmentType': _employmentType.text.trim(),
        'description': _description.text.trim(),
        'requirements': _requirements.text
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(),
        'vacancies': int.tryParse(_vacancies.text.trim()),
        'category': _category,
        'imageUrl': _imageUrl.text.trim(),
        'logoUrl': _logoUrl.text.trim(),
        if (_category == PesoJobCategories.localRecruitmentActivity) ...{
          'recruitmentDate': _recruitmentDate.text,
          'recruitmentEndDate': _recruitmentEndDate.text,
        },
      });
      final created = response['job'];
      if (!mounted) return;
      setState(() {
        if (created is Map) _jobs.insert(0, Map<String, dynamic>.from(created));
        _title.clear();
        _company.clear();
        _salary.clear();
        _description.clear();
        _requirements.clear();
        _imageUrl.clear();
        _logoUrl.clear();
        _vacancies.text = '1';
      });
      _notice('Job posting created successfully.');
    } catch (error) {
      if (!mounted) return;
      _notice(
        error is PesoApiException
            ? error.message
            : 'Could not create the job posting.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setJobActive(Map<String, dynamic> job, bool active) async {
    final id = job['id']?.toString() ?? '';
    if (id.isEmpty) {
      _notice('This job has no saved record ID yet.', isError: true);
      return;
    }
    try {
      final response = await PesoApiClient.adminSetJobStatus(
        id,
        active: active,
      );
      final raw = response['job'];
      if (!mounted) return;
      if (raw is Map) {
        final updated = Map<String, dynamic>.from(raw);
        final index = _jobs.indexWhere((item) => item['id']?.toString() == id);
        setState(() {
          if (index >= 0) _jobs[index] = updated;
        });
      } else {
        await _loadJobs();
      }
      _notice(active ? 'Job posting reactivated.' : 'Job posting deactivated.');
    } catch (error) {
      if (!mounted) return;
      _notice(
        error is PesoApiException
            ? error.message
            : 'Could not update this job posting.',
        isError: true,
      );
    }
  }

  Future<void> _deleteJob(Map<String, dynamic> job) async {
    final id = job['id']?.toString() ?? '';
    if (id.isEmpty || _saving) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove this job from listings?'),
        content: Text(
          'Remove "${job['title']?.toString() ?? 'Untitled job'}" from all active listings? Saved applications and history remain for audit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete job'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await PesoApiClient.adminDeleteJob(id);
      if (mounted) {
        await _loadJobs();
        if (mounted) _notice('Job removed from the saved database.');
      }
    } catch (error) {
      if (mounted) {
        _notice(
          error is PesoApiException ? error.message : 'Could not delete the job. The backend deletion API may not be ready.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteAllJobs() async {
    if (_jobs.isEmpty || _loading || _saving) return;
    final controller = TextEditingController();
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Remove ALL stored jobs?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This removes every stored job from active listings, '
                'including jobs not displayed here. Historical applications and '
                'audit records remain. Type DELETE ALL JOBS to confirm.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                onChanged: (_) => update(() {}),
                decoration: const InputDecoration(
                  labelText: 'Confirmation phrase',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.trim() != 'DELETE ALL JOBS'
                  ? null
                  : () => Navigator.pop(dialog, true),
              child: const Text('Permanently delete all jobs'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (approved != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await PesoApiClient.adminDeleteAllJobs(confirmation: 'DELETE ALL JOBS');
      if (mounted) {
        await _loadJobs();
        if (mounted) _notice('All stored jobs removed from active listings.');
      }
    } catch (error) {
      if (mounted) {
        _notice(
          error is PesoApiException ? error.message : 'Could not delete jobs. The backend deletion API may not be ready.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String message, {bool isError = false}) {
    isError
        ? AppToast.error(context, message)
        : AppToast.success(context, message);
  }

  Future<void> _pickAndUploadImage(
    TextEditingController target, {
    required String label,
  }) async {
    if (_saving || _uploadingImage || !mounted) return;
    setState(() => _uploadingImage = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _notice('Could not read the selected image. Choose it again.', isError: true);
        return;
      }
      final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
      final mimeType = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => '',
      };
      if (mimeType.isEmpty) {
        _notice('Choose a JPG, PNG, or WEBP image.', isError: true);
        return;
      }
      if (bytes.length > 5 * 1024 * 1024) {
        _notice('Job images must be 5 MB or smaller.', isError: true);
        return;
      }
      final response = await PesoApiClient.adminUploadJobImage(
        fileName: file.name,
        mimeType: mimeType,
        bytes: bytes,
      );
      if (!mounted) return;
      final url = response['imageUrl']?.toString() ?? '';
      if (url.isEmpty || _validateImageUrl(url) != null) {
        throw const FormatException('The image upload did not return a usable URL.');
      }
      setState(() => target.text = url);
      _notice('$label uploaded. Publish the job to make it available.');
    } catch (error) {
      if (mounted) {
        _notice(
          error is PesoApiException ? error.message : 'Could not upload the image. Please retry.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  String? _validateImageUrl(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority || !['http', 'https'].contains(uri.scheme)) {
      return 'Enter a direct HTTP(S) image URL or upload a file.';
    }
    if (['photos.app.goo.gl', 'photos.google.com'].contains(uri.host.toLowerCase())) {
      return 'Google Photos sharing links cannot be embedded. Upload the image instead.';
    }
    return null;
  }

  Widget _imageField(TextEditingController controller, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _field(controller, '$label URL (optional)',
        keyboardType: TextInputType.url,
        validator: _validateImageUrl,
      ),
      TextButton.icon(
        onPressed: _saving || _uploadingImage
            ? null
            : () => _pickAndUploadImage(controller, label: label),
        icon: const Icon(Icons.upload_file_outlined),
        label: Text('Upload $label'),
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    int maxLines = 1,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      validator:
          validator ??
          (value) => value == null || value.trim().isEmpty ? 'Required' : null,
      decoration: pesoInputDecoration(context, label: label),
    );
  }

  Widget _jobCard(Map<String, dynamic> job, bool compact) {
    final category = job['category']?.toString();
    final expired =
        category == PesoJobCategories.localRecruitmentActivity &&
        !PesoJobCategories.isVisible(job);
    final active =
        (job['status']?.toString() ?? 'active') == 'active' && !expired;
    final expiry = PesoJobCategories.expiryText(job);
    final danger = PesoToneColors.of(context, PesoTone.danger).foreground;
    return PesoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PesoStatusBadge(
                label: PesoJobCategories.labelWithShortName(category),
                tone: PesoTone.brand,
                icon: Icons.sell_outlined,
              ),
              PesoStatusBadge(
                label: expired ? 'Expired' : (active ? 'Active' : 'Inactive'),
                tone: expired
                    ? PesoTone.danger
                    : (active ? PesoTone.success : PesoTone.neutral),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            job['title']?.toString() ?? 'Untitled job',
            style: PesoType.sectionTitle(context),
          ),
          const SizedBox(height: 4),
          Text(
            '${job['company'] ?? 'Employer'} • ${job['location'] ?? 'Location not set'}',
            style: PesoType.body(context).copyWith(fontSize: 14),
          ),
          const SizedBox(height: 8),
          Text(
            '${job['salary'] ?? 'Salary not set'} • ${job['employmentType'] ?? 'Type not set'} • ${job['vacancies'] == null ? 'Vacancies not specified' : '${job['vacancies']} slot(s)'}',
            style: PesoType.label(context),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.schedule,
                size: 18,
                color: expiry == 'Expired' ? danger : context.pesoTextMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  expiry,
                  style: PesoType.caption(context).copyWith(
                    fontSize: 13.5,
                    color: expiry == 'Expired' ? danger : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if ((job['description']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              job['description'].toString(),
              maxLines: compact ? 3 : 4,
              overflow: TextOverflow.ellipsis,
              style: PesoType.body(context).copyWith(fontSize: 14),
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PesoButton(
                  label: active ? 'Deactivate' : 'Reactivate',
                  icon: active
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                  variant: PesoButtonVariant.secondary,
                  onPressed: _saving || expired
                      ? null
                      : () => _setJobActive(job, !active),
                ),
                PesoButton(
                  label: 'Delete',
                  icon: Icons.delete_outline,
                  variant: PesoButtonVariant.text,
                  onPressed: _saving ? null : () => _deleteJob(job),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 720;
    final fieldWidth = compact ? width - 72 : (width < 1120 ? 310.0 : 350.0);
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? 16 : 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Job Postings',
                        style: PesoType.pageTitle(context, compact: compact),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Create and manage PESO opportunities.',
                        style: PesoType.body(context),
                      ),
                    ],
                  ),
                  PesoButton(
                    label: 'Refresh',
                    icon: Icons.refresh,
                    variant: PesoButtonVariant.secondary,
                    loading: _loading,
                    onPressed: _loading ? null : _loadJobs,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              PesoCard(
                padding: EdgeInsets.all(compact ? 16 : 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PesoSectionHeader(
                        title: 'Create a job posting',
                        subtitle: 'Choose a category. Every posting uses the regular PESO job qualification process.',
                        icon: Icons.post_add_rounded,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _category,
                        dropdownColor: context.pesoSurface,
                        decoration: pesoInputDecoration(
                          context,
                          label: 'Job category',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: PesoJobCategories.walkInApplication,
                            child: Text(
                              'Walk-in Application',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: PesoJobCategories.localRecruitmentActivity,
                            child: Text(
                              'Local Recruitment Activity (LRA)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: PesoJobCategories.seap,
                            child: Text(
                              'SEAP Program',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: PesoJobCategories.gip,
                            child: Text(
                              'Government Internship Program (GIP)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() => _category = value);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      PesoNotice(
                        tone: PesoTone.info,
                        icon: Icons.event_available_outlined,
                        message:
                            _category ==
                                PesoJobCategories.localRecruitmentActivity
                            ? 'Local Recruitment Activity: expires at the end of the final scheduled recruitment day (11:59 PM Philippine time).'
                            : '${PesoJobCategories.label(_category)}: remains listed until an Admin deactivates it. No automatic expiration.',
                      ),
                      const SizedBox(height: 16),
                      if (_category ==
                          PesoJobCategories.localRecruitmentActivity) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final entry
                                in <(TextEditingController, String)>[
                                  (
                                    _recruitmentDate,
                                    'First recruitment day (PHT)',
                                  ),
                                  (
                                    _recruitmentEndDate,
                                    'Final recruitment day (PHT)',
                                  ),
                                ])
                              SizedBox(
                                width: fieldWidth,
                                child: TextFormField(
                                  controller: entry.$1,
                                  readOnly: true,
                                  onTap: () => _pickRecruitmentDay(entry.$1),
                                  decoration: pesoInputDecoration(
                                    context,
                                    label: entry.$2,
                                    suffixIcon: const Icon(
                                      Icons.calendar_month,
                                    ),
                                  ),
                                  validator: (value) {
                                    if (DateTime.tryParse(value ?? '') ==
                                        null) {
                                      return 'Choose a recruitment date';
                                    }
                                    if (entry.$1 == _recruitmentEndDate &&
                                        _recruitmentEndDate.text.compareTo(
                                              _recruitmentDate.text,
                                            ) <
                                            0) {
                                      return 'Final day cannot be before first day';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: fieldWidth,
                            child: _field(_title, 'Job title'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(_company, 'Employer / company'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(_location, 'Work location'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(_salary, 'Salary / compensation'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(_employmentType, 'Employment type'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(
                              _vacancies,
                              'Number of vacancies (optional)',
                              keyboardType: TextInputType.number,
                              validator: (value) {
                                final text = value?.trim() ?? '';
                                if (text.isEmpty) return null;
                                final count = int.tryParse(text);
                                if (count == null ||
                                    count < 1 ||
                                    count > 100000) {
                                  return 'Enter a positive whole number';
                                }
                                return null;
                              },
                            ),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _imageField(_logoUrl, 'Employer logo'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _imageField(_imageUrl, 'Job image'),
                          ),
                          SizedBox(
                            width: fieldWidth,
                            child: _field(
                              _requirements,
                              'Requirements (comma-separated)',
                              maxLines: 2,
                              validator: (_) => null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _field(_description, 'Job description', maxLines: 4),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: PesoButton(
                          label: _saving ? 'Saving…' : 'Publish job',
                          icon: Icons.publish,
                          loading: _saving,
                          onPressed: _saving || _uploadingImage ? null : _createJob,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Saved job postings',
                    style: PesoType.sectionTitle(context)
                        .copyWith(fontSize: 20),
                  ),
                  PesoStatusChip(
                    label: '${_jobs.length} saved',
                    tone: PesoTone.neutral,
                  ),
                  PesoButton(
                    label: 'Delete all stored jobs',
                    icon: Icons.delete_forever_outlined,
                    variant: PesoButtonVariant.text,
                    onPressed: _saving || _loading || _jobs.isEmpty
                        ? null
                        : _deleteAllJobs,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_nextPageToken != null && !_loading)
                Center(
                  child: PesoButton(
                    label: _loadingMore ? 'Loading...' : 'Load more saved jobs',
                    icon: Icons.expand_more,
                    variant: PesoButtonVariant.secondary,
                    loading: _loadingMore,
                    onPressed: _loadingMore ? null : _loadMoreJobs,
                  ),
                ),
              if (_loadError != null)
                PesoCard(
                  child: PesoErrorState(
                    title: 'Could not load saved postings',
                    message: _loadError!,
                    onRetry: _loading ? null : _loadJobs,
                  ),
                )
              else if (_loading && _jobs.isEmpty)
                const Column(
                  children: [
                    PesoSkeleton(height: 150, radius: PesoTokens.radiusLG),
                    SizedBox(height: 12),
                    PesoSkeleton(height: 150, radius: PesoTokens.radiusLG),
                  ],
                )
              else if (_jobs.isEmpty)
                const PesoCard(
                  child: PesoEmptyState(
                    icon: Icons.work_outline_rounded,
                    title: 'No saved postings yet',
                    message:
                        'Create one above to make it available to job seekers.',
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cardWidth = constraints.maxWidth >= 900
                        ? (constraints.maxWidth - 16) / 2
                        : constraints.maxWidth;
                    return Column(
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 16,
                          children: _jobs
                              .take(_visibleJobs)
                              .map(
                                (job) => SizedBox(
                                  width: cardWidth,
                                  child: _jobCard(job, compact),
                                ),
                              )
                              .toList(),
                        ),
                        if (_visibleJobs < _jobs.length)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: PesoButton(
                              label:
                                  'Show more saved jobs ($_visibleJobs/${_jobs.length})',
                              icon: Icons.expand_more,
                              variant: PesoButtonVariant.secondary,
                              onPressed: () =>
                                  setState(() => _visibleJobs += 24),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
