import 'package:flutter/material.dart';

import '../../peso_models/job_posting.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/facebook_source_badge.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/peso_theme.dart';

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

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  /// Keep cards compact in three columns on phones, then expand with width.
  static int _columnsFor(double width) =>
      width < 520 ? 3 : (width < 820 ? 2 : 3);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animationDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final jobs = _visibleJobs;
    final hasHistoricalListings = widget.jobs.any(
      (job) => job['isHistoricalListing'] == true,
    );

    return ColoredBox(
      key: const Key('user-vacancies-view'),
      color: theme.scaffoldBackgroundColor,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 28,
          compact ? 20 : 32,
          compact ? 16 : 28,
          32,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hasHistoricalListings
                      ? 'Historical PESO listings'
                      : 'Vacancies',
                  style: TextStyle(
                    color: context.pesoTextPrimary,
                    fontSize: compact ? 24 : 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  hasHistoricalListings
                      ? 'These older source listings are not confirmed current openings. Contact PESO Montalban before travelling or applying.'
                      : 'Browse current PESO openings. Search by role, employer, or location.',
                  style: TextStyle(
                    color: context.pesoTextSecondary,
                    fontSize: 14.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  key: const Key('user-vacancies-search'),
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Search vacancies',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear vacancy search',
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded),
                          ),
                    filled: true,
                    fillColor: context.pesoSurface,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                      borderSide: BorderSide(color: context.pesoBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                      borderSide: BorderSide(color: context.pesoBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                      borderSide: BorderSide(
                        color: context.pesoAccent,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _query.isNotEmpty
                            ? 'Search results'
                            : hasHistoricalListings
                            ? 'Historical source listings'
                            : 'Current openings',
                        style: TextStyle(
                          color: context.pesoTextPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!widget.jobsLoading && widget.jobLoadError == null)
                      PesoStatusChip(
                        label:
                            '${jobs.length} ${hasHistoricalListings ? (jobs.length == 1 ? 'listing' : 'listings') : (jobs.length == 1 ? 'opening' : 'openings')}',
                        tone: hasHistoricalListings
                            ? PesoTone.warning
                            : PesoTone.brand,
                        dense: true,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.jobsLoading)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = _columnsFor(constraints.maxWidth);
                      return _VacancyWrap(
                        maxWidth: constraints.maxWidth,
                        columns: columns,
                        children: [
                          for (var i = 0; i < columns * 2; i++)
                            _VacancySkeleton(row: columns == 1),
                        ],
                      );
                    },
                  )
                else if (widget.jobLoadError != null)
                  PesoErrorState(
                    title: 'Vacancies are not available right now',
                    message: widget.jobLoadError!,
                    onRetry: widget.onRetryJobs,
                  )
                else if (jobs.isEmpty)
                  PesoEmptyState(
                    icon: _query.isEmpty
                        ? Icons.work_outline_rounded
                        : Icons.search_off_rounded,
                    title: _query.isEmpty
                        ? hasHistoricalListings
                              ? 'No historical listings found'
                              : 'No published vacancies yet'
                        : 'No matching openings',
                    message: _query.isEmpty
                        ? hasHistoricalListings
                              ? 'No saved PESO source listings are available.'
                              : 'There are no current published openings. Please check again later.'
                        : hasHistoricalListings
                        ? 'No historical listings match "${_query.trim()}". Try another search.'
                        : 'No current openings match "${_query.trim()}". Try another search.',
                    action: _query.isEmpty
                        ? null
                        : TextButton.icon(
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            label: const Text('Clear search'),
                          ),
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
                        final columns = _columnsFor(constraints.maxWidth);
                        return _VacancyWrap(
                          maxWidth: constraints.maxWidth,
                          columns: columns,
                          children: [
                            for (var index = 0; index < jobs.length; index++)
                              UserVacancyCard(
                                job: jobs[index],
                                index: index,
                                row: columns == 1,
                                onTap: () => widget.onOpenJob(jobs[index]),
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

class _VacancyWrap extends StatelessWidget {
  const _VacancyWrap({
    required this.maxWidth,
    required this.columns,
    required this.children,
  });

  final double maxWidth;
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const spacing = 14.0;
    final cardWidth = (maxWidth - spacing * (columns - 1)) / columns;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final child in children) SizedBox(width: cardWidth, child: child),
      ],
    );
  }
}

class UserVacancyCard extends StatefulWidget {
  const UserVacancyCard({
    super.key,
    required this.job,
    required this.index,
    required this.row,
    required this.onTap,
    this.cardKey,
  });

  final Map<String, dynamic> job;
  final int index;
  final Key? cardKey;

  /// Phone layout: picture on the left, details on the right.
  final bool row;
  final VoidCallback onTap;

  @override
  State<UserVacancyCard> createState() => _UserVacancyCardState();
}

class _UserVacancyCardState extends State<UserVacancyCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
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
    final isHistorical = job['isHistoricalListing'] == true;
    final fromFacebook = isFacebookSourcedJob(job);
    final compactCard = !widget.row && MediaQuery.sizeOf(context).width < 520;
    final radius = BorderRadius.circular(PesoTokens.radiusLG);

    final picture = _VacancyPicture(
      job: job,
      company: company,
      compact: widget.row || compactCard,
      cacheWidth:
          ((widget.row
                      ? 96
                      : compactCard
                      ? 130
                      : 380) *
                  MediaQuery.devicePixelRatioOf(context))
              .ceil(),
    );

    final meta = <Widget>[
      _VacancyMeta(
        icon: Icons.business_rounded,
        label: company,
        compact: compactCard,
      ),
      SizedBox(height: compactCard ? 3 : 4),
      _VacancyMeta(
        icon: Icons.location_on_outlined,
        label: location,
        compact: compactCard,
      ),
      // How well this job fits the saved NSRP Form 1 and resume (1–100%).
      if (job['qualificationScore'] is int && !isHistorical) ...[
        SizedBox(height: compactCard ? 4 : 6),
        PesoStatusChip(
          key: ValueKey<String>('vacancy-fit-${job['id'] ?? title}'),
          label: '${job['qualificationScore']}% fit',
          tone: (job['qualificationScore'] as int) >= 50
              ? PesoTone.success
              : PesoTone.warning,
          icon: Icons.auto_awesome_rounded,
          dense: true,
        ),
      ],
      if (employmentType.isNotEmpty || (vacancies?.isNotEmpty ?? false)) ...[
        SizedBox(height: compactCard ? 3 : 4),
        _VacancyMeta(
          icon: Icons.schedule_rounded,
          label: [
            if (employmentType.isNotEmpty) employmentType,
            if (vacancies != null && vacancies.isNotEmpty)
              '$vacancies ${vacancies == '1' ? 'opening' : 'openings'}',
          ].join(' · '),
          compact: compactCard,
        ),
      ],
      // Small cards have no room for a line; they show the icon on the photo.
      if (fromFacebook && !compactCard) ...[
        const SizedBox(height: 8),
        FacebookSourceBadge(job: job),
      ],
    ];

    final footer = Row(
      children: [
        if (category != null && category.isNotEmpty)
          Flexible(
            child: PesoStatusChip(
              label: isHistorical
                  ? compactCard
                        ? 'Historical'
                        : 'Historical source'
                  : PesoJobCategories.labelWithShortName(category),
              tone: isHistorical ? PesoTone.warning : PesoTone.success,
              dense: true,
            ),
          )
        else
          const Spacer(),
        SizedBox(width: compactCard ? 2 : 6),
        if (!widget.row && !compactCard) ...[
          Text(
            'View details',
            style: TextStyle(
              color: context.pesoAccent,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 2),
        ],
        Icon(
          widget.row
              ? Icons.chevron_right_rounded
              : Icons.arrow_forward_rounded,
          size: widget.row ? 22 : (compactCard ? 12 : 16),
          color: context.pesoAccent,
        ),
      ],
    );

    final titleText = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.pesoTextPrimary,
        fontSize: widget.row ? 15.5 : (compactCard ? 11.5 : 16),
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        height: compactCard ? 1.15 : 1.25,
      ),
    );

    final Widget content = widget.row
        ? IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 96, child: picture),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleText,
                        const SizedBox(height: 6),
                        ...meta,
                        const SizedBox(height: 10),
                        footer,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: compactCard ? 78 : 120,
                child: fromFacebook && compactCard
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          picture,
                          Positioned(
                            left: 4,
                            top: 4,
                            child: FacebookSourceBadge(job: job, compact: true),
                          ),
                        ],
                      )
                    : picture,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compactCard ? 8 : 16,
                  compactCard ? 8 : 14,
                  compactCard ? 8 : 16,
                  compactCard ? 8 : 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleText,
                    SizedBox(height: compactCard ? 4 : 8),
                    ...meta,
                    SizedBox(height: compactCard ? 6 : 12),
                    footer,
                  ],
                ),
              ),
            ],
          );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: duration,
        transform: Matrix4.translationValues(0, _isHovered ? -2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: _isHovered && !context.isPesoDark
              ? const [
                  BoxShadow(
                    color: Color(0x1F006D37),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: context.pesoSurface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: _isHovered ? context.pesoAccent : context.pesoBorder,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key:
                widget.cardKey ??
                ValueKey<String>(
                  'user-vacancy-${job['id']?.toString() ?? widget.index.toString()}',
                ),
            onTap: widget.onTap,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _VacancyPicture extends StatelessWidget {
  const _VacancyPicture({
    required this.job,
    required this.company,
    required this.compact,
    required this.cacheWidth,
  });

  final Map<String, dynamic> job;
  final String company;
  final bool compact;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final isHistorical = job['isHistoricalListing'] == true;
    return Stack(
      fit: StackFit.expand,
      children: [
        PesoNetworkImage(
          imageUrl: job['image']?.toString(),
          fallbackAsset:
              job['imageFallback']?.toString() ??
              PesoImageAssets.jobFallbackFor(job),
          cacheWidth: cacheWidth,
          fit: BoxFit.cover,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x0A000000), Color(0x66000000)],
            ),
          ),
        ),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isHistorical
                  ? Theme.of(context).colorScheme.tertiary
                  : PesoTokens.brandGreen,
              borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
            ),
            child: Text(
              isHistorical ? 'Historical' : 'Open',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Positioned(
          right: 8,
          bottom: 8,
          child: Container(
            width: compact ? 30 : 34,
            height: compact ? 30 : 34,
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: PesoEmployerLogo(
              company: company,
              logoUrl: pesoJobLogoUrl(job),
              size: compact ? 20 : 24,
            ),
          ),
        ),
      ],
    );
  }
}

class _VacancyMeta extends StatelessWidget {
  const _VacancyMeta({
    required this.icon,
    required this.label,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: compact ? 11 : 15, color: context.pesoTextMuted),
        SizedBox(width: compact ? 3 : 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.pesoTextSecondary,
              fontSize: compact ? 9 : 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _VacancySkeleton extends StatelessWidget {
  const _VacancySkeleton({required this.row});

  final bool row;

  @override
  Widget build(BuildContext context) {
    final lines = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          PesoSkeleton(height: 16, width: 160),
          SizedBox(height: 10),
          PesoSkeleton(height: 12, width: 120),
          SizedBox(height: 6),
          PesoSkeleton(height: 12, width: 100),
        ],
      ),
    );
    return Semantics(
      label: 'Loading vacancies',
      child: PesoCard(
        padding: EdgeInsets.zero,
        child: row
            ? Row(
                children: [
                  const PesoSkeleton(width: 96, height: 104, radius: 0),
                  Expanded(child: lines),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [const PesoSkeleton(height: 120, radius: 0), lines],
              ),
      ),
    );
  }
}
