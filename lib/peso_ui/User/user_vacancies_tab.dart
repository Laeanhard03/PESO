import 'package:flutter/material.dart';

import '../../peso_models/job_posting.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../Reusable_Designs/peso_images.dart';

class UserVacanciesTab extends StatefulWidget {
  const UserVacanciesTab({
    super.key,
    required this.jobs,
    required this.onOpenJob,
    this.jobsLoading = false,
    this.jobLoadError,
    this.onRetryJobs,
  });

  final List<Map<String, dynamic>> jobs;
  final ValueChanged<Map<String, dynamic>> onOpenJob;
  final bool jobsLoading;
  final String? jobLoadError;
  final VoidCallback? onRetryJobs;

  @override
  State<UserVacanciesTab> createState() => _UserVacanciesTabState();
}

class _UserVacanciesTabState extends State<UserVacanciesTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visibleJobs {
    final query = _query.trim().toLowerCase();
    final visible = widget.jobs.where(PesoJobCategories.isVisible);
    if (query.isEmpty) return visible.toList(growable: false);
    return visible
        .where((job) {
          return [
            job['title'],
            job['company'],
            job['location'],
            job['employmentType'],
            job['type'],
            job['category'],
          ].any(
            (value) => value?.toString().toLowerCase().contains(query) ?? false,
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animationDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final jobs = _visibleJobs;

    return ColoredBox(
      key: const Key('user-vacancies-view'),
      color: theme.scaffoldBackgroundColor,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 28,
          compact ? 18 : 28,
          compact ? 16 : 28,
          28,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Vacancies',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Browse current PESO openings. Search by role, employer, or location.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  key: const Key('user-vacancies-search'),
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search vacancies',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear vacancy search',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    filled: true,
                    fillColor: colors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _query.isEmpty ? 'Current openings' : 'Search results',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${jobs.length} ${jobs.length == 1 ? 'opening' : 'openings'}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (widget.jobsLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (widget.jobLoadError != null)
                  _VacanciesMessage(
                    icon: Icons.cloud_off_outlined,
                    message: widget.jobLoadError!,
                    actionLabel: 'Retry',
                    onAction: widget.onRetryJobs,
                  )
                else if (jobs.isEmpty)
                  _VacanciesMessage(
                    icon: Icons.work_outline_rounded,
                    message: _query.isEmpty
                        ? 'There are no current published openings. Please check again later.'
                        : 'No current openings match "${_query.trim()}". Try another search.',
                    actionLabel: _query.isEmpty ? null : 'Clear search',
                    onAction: _query.isEmpty
                        ? null
                        : () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                  )
                else
                  AnimatedSwitcher(
                    duration: animationDuration,
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.025),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: LayoutBuilder(
                      key: ValueKey<String>(_query.trim().toLowerCase()),
                      builder: (context, constraints) {
                        const spacing = 10.0;
                        final columns = compact
                            ? 2
                            : constraints.maxWidth < 600
                            ? 2
                            : 3;
                        final cardWidth =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                            columns;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (var index = 0; index < jobs.length; index++)
                              SizedBox(
                                width: cardWidth,
                                child: _VacancyCard(
                                  job: jobs[index],
                                  index: index,
                                  onTap: () => widget.onOpenJob(jobs[index]),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VacancyCard extends StatefulWidget {
  const _VacancyCard({
    required this.job,
    required this.index,
    required this.onTap,
  });

  final Map<String, dynamic> job;
  final int index;
  final VoidCallback onTap;

  @override
  State<_VacancyCard> createState() => _VacancyCardState();
}

class _VacancyCardState extends State<_VacancyCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final job = widget.job;
    final title = (job['title']?.toString().trim() ?? '').isEmpty
        ? 'Position details'
        : job['title'].toString().trim();
    final company = (job['company']?.toString().trim() ?? '').isEmpty
        ? 'Employer not listed'
        : job['company'].toString().trim();
    final location = (job['location']?.toString().trim() ?? '').isEmpty
        ? 'Location not listed'
        : job['location'].toString().trim();
    final category = job['category']?.toString();
    final employmentType =
        (job['employmentType'] ?? job['type'])?.toString().trim() ?? '';
    final vacancies = (job['vacancies'] ?? job['vacancyCount'])?.toString();
    final imageUrl = job['image']?.toString();
    final imageFallback =
        job['imageFallback']?.toString() ?? PesoImageAssets.jobFallbackFor(job);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: duration,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _isHovered ? colors.primary : colors.outlineVariant,
          ),
          boxShadow: _isHovered
              ? [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: ValueKey<String>(
              'user-vacancy-${job['id']?.toString() ?? widget.index.toString()}',
            ),
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: compact ? 78 : 110,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PesoNetworkImage(
                          imageUrl: imageUrl,
                          fallbackAsset: imageFallback,
                          fit: BoxFit.cover,
                        ),
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Open',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 7,
                          bottom: 6,
                          child: Container(
                            width: 28,
                            height: 28,
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: PesoEmployerLogo(
                              company: company,
                              logoUrl: job['logoUrl']?.toString(),
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 9 : 13,
                      compact ? 8 : 12,
                      compact ? 9 : 13,
                      compact ? 8 : 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onSurface,
                            fontSize: compact ? 11 : 15,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 5),
                        _VacancyInfoChip(
                          icon: Icons.business_rounded,
                          label: company,
                        ),
                        const SizedBox(height: 4),
                        _VacancyInfoChip(
                          icon: Icons.location_on_outlined,
                          label: location,
                        ),
                        if (employmentType.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          _VacancyInfoChip(
                            icon: Icons.schedule_rounded,
                            label: employmentType,
                          ),
                        ],
                        if (vacancies != null && vacancies.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          _VacancyInfoChip(
                            icon: Icons.work_outline_rounded,
                            label:
                                '$vacancies ${vacancies == '1' ? 'opening' : 'openings'}',
                          ),
                        ],
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            if (category != null && category.isNotEmpty)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.secondaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    PesoJobCategories.labelWithShortName(
                                      category,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSecondaryContainer,
                                      fontSize: compact ? 9 : null,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            const SizedBox(width: 4),
                            Text(
                              'View details',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: compact ? 9 : null,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: compact ? 12 : 15,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VacancyInfoChip extends StatelessWidget {
  const _VacancyInfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: colors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VacanciesMessage extends StatelessWidget {
  const _VacanciesMessage({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: colors.primary),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
