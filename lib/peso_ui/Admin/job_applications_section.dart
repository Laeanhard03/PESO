import 'package:flutter/material.dart';

import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

/// Admin view of screening applications submitted by job seekers from the
/// job feed ("Continue Application"). Each row holds the applicant, the job,
/// the submitted answers and the timestamp.
class JobApplicationsSection extends StatefulWidget {
  const JobApplicationsSection({super.key});

  @override
  State<JobApplicationsSection> createState() => _JobApplicationsSectionState();
}

class _JobApplicationsSectionState extends State<JobApplicationsSection> {
  List<Map<String, dynamic>> _applications = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _loadingMore = false;
  String? _nextPageToken;
  String? _savingStatusId;
  static const _statusNames = <String, String>{
    'submitted': 'Submitted',
    'under_review': 'Under review',
    'matched': 'Qualified for PESO referral',
    'accepted': 'Accepted',
    'rejected': 'Declined',
    'action_required': 'Action needed',
  };
  String? _loadError;
  int? _expandedIndex;

  @override
  void initState() {
    super.initState();
    _loadApplications();
  }

  Future<void> _loadApplications() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final response = await PesoApiClient.adminListApplications(limit: 100);
      final records = response['applications'];
      if (!mounted) return;
      setState(() {
        _applications = records is List
            ? records
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : <Map<String, dynamic>>[];
        _nextPageToken = response['nextPageToken']?.toString();
        _expandedIndex = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error is PesoApiException
            ? error.message
            : 'Could not load job applications.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMoreApplications() async {
    final token = _nextPageToken;
    if (token == null || _loadingMore || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final response = await PesoApiClient.adminListApplications(
        limit: 100,
        pageToken: token,
      );
      final rows = response['applications'];
      if (rows is! List) {
        throw const FormatException('Invalid applications response');
      }
      if (!mounted) return;
      final ids = _applications.map((row) => row['id']?.toString()).toSet();
      setState(() {
        _applications.addAll(
          rows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .where((row) => ids.add(row['id']?.toString())),
        );
        _nextPageToken = response['nextPageToken']?.toString();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not load more applications. Retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _setOfficialStatus(
    Map<String, dynamic> row,
    String status,
  ) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty || _savingStatusId != null) return;
    setState(() => _savingStatusId = id);
    try {
      final response = await PesoApiClient.adminSetApplicationStatus(
        id,
        status,
      );
      final saved = response['application'];
      if (saved is! Map) {
        throw const FormatException('Invalid application status response');
      }
      if (!mounted) return;
      final index = _applications.indexWhere(
        (item) => item['id']?.toString() == id,
      );
      setState(() {
        if (index >= 0) _applications[index] = Map<String, dynamic>.from(saved);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Official status updated: ${_statusNames[status] ?? status}.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is PesoApiException
                ? error.message
                : 'Unable to save the official application status.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingStatusId = null);
    }
  }

  /// Display-only colour for each official status; the values are unchanged.
  static PesoTone _statusTone(String? status) => switch (status) {
    'accepted' || 'matched' => PesoTone.success,
    'rejected' => PesoTone.danger,
    'action_required' => PesoTone.warning,
    'under_review' => PesoTone.info,
    _ => PesoTone.neutral,
  };

  String _labelFor(String key) {
    switch (key) {
      case 'experience':
        return 'Experience';
      case 'availability':
        return 'Start';
      case 'willingToWork':
        return 'Willing to work';
      case 'interviewWilling':
        return 'Interview';
      case 'driverLicense':
        return 'Driver license';
      case 'certificate':
        return 'Certificate';
      case 'education':
        return 'Education';
      case 'computerSkills':
        return 'Computer skills';
      default:
        return key;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          PesoSkeleton(height: 132, radius: PesoTokens.radiusLG),
          SizedBox(height: 12),
          PesoSkeleton(height: 132, radius: PesoTokens.radiusLG),
          SizedBox(height: 12),
          PesoSkeleton(height: 132, radius: PesoTokens.radiusLG),
        ],
      );
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: PesoErrorState(
            title: 'Could not load applications',
            message: _loadError!,
            onRetry: _loadApplications,
          ),
        ),
      );
    }
    if (_applications.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: PesoEmptyState(
            icon: Icons.inbox_outlined,
            title: 'No applications yet',
            message: 'No job applications submitted yet.',
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadApplications,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _applications.length + (_nextPageToken == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          if (index == _applications.length) {
            return Center(
              child: PesoButton(
                label: _loadingMore
                    ? 'Loading applications...'
                    : 'Load more applications',
                icon: Icons.expand_more_rounded,
                variant: PesoButtonVariant.secondary,
                loading: _loadingMore,
                onPressed: _loadingMore ? null : _loadMoreApplications,
              ),
            );
          }
          final app = _applications[index];
          final answers = app['answers'] is Map
              ? Map<String, dynamic>.from(app['answers'] as Map)
              : <String, dynamic>{};
          final expanded = _expandedIndex == index;
          final status = app['status']?.toString();
          return PesoCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            (app['applicantName'] ??
                                    app['applicantEmail'] ??
                                    'Applicant')
                                .toString(),
                            style: PesoType.label(context).copyWith(
                              color: context.pesoTextPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (app['applicantEmail'] ?? '').toString(),
                            style: PesoType.caption(context)
                                .copyWith(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: PesoStatusBadge(
                        label: _statusNames[status] ?? 'Submitted',
                        tone: _statusTone(status),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Update official PESO application status',
                      enabled: _savingStatusId == null,
                      icon: _savingStatusId == app['id']?.toString()
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.edit_note_rounded),
                      onSelected: (status) => _setOfficialStatus(app, status),
                      itemBuilder: (context) => _statusNames.entries
                          .map(
                            (entry) => PopupMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${app['jobTitle'] ?? 'Untitled job'} @ ${app['employer'] ?? 'Employer'}',
                  style: PesoType.label(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  '${app['location'] ?? ''}  •  ${app['submittedAt'] ?? ''}',
                  style: PesoType.caption(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                PesoButton(
                  label: expanded ? 'Hide answers' : 'View answers',
                  icon: expanded ? Icons.expand_less : Icons.expand_more,
                  variant: PesoButtonVariant.text,
                  onPressed: () => setState(() {
                    _expandedIndex = expanded ? null : index;
                  }),
                ),
                if (expanded) ...<Widget>[
                  Divider(color: context.pesoBorder),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: answers.entries
                        .map(
                          (entry) => PesoStatusChip(
                            label: '${_labelFor(entry.key)}: ${entry.value}',
                            tone: PesoTone.neutral,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
