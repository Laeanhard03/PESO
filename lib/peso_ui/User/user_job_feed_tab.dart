import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../../peso_models/job_posting.dart';
import '../../peso_logic/job_listing_localization.dart';
import 'notice_role_selector.dart';
import '../Reusable_Designs/responsive_layout.dart';
import '../Reusable_Designs/animated_entrance.dart';
import '../Reusable_Designs/peso_premium_ui.dart';
import '../Reusable_Designs/peso_theme.dart';
import '../Reusable_Designs/peso_events_calendar.dart';
import 'user_profile_avatar.dart';

void _ignoreCategoryChange(String category) {}
Future<void> _openPublicPdfSource(String? value) async {
  final uri = Uri.tryParse(value ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      !const {'montalban.gov.ph', 'dev.montalban.gov.ph'}.contains(uri.host)) {
    return;
  }
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Keep an unsupported or unavailable external browser from breaking the feed.
  }
}

class UserJobFeedTab extends StatelessWidget {
  final String userName;
  final Uint8List? profilePhotoBytes;
  final String avatarStyle;
  final List<Map<String, dynamic>> events;
  final bool eventsLoading;
  final String? eventsLoadError;
  final VoidCallback? onRetryEvents;
  final List<Map<String, dynamic>> availableJobs;
  final bool jobsLoading;
  final String? jobLoadError;
  final VoidCallback? onRetryJobs;
  final bool hasMoreJobs;
  final bool loadingMoreJobs;
  final VoidCallback? onLoadMoreJobs;
  final List<String> interestLabels;
  final String preferredOccupation;
  final TextEditingController? searchController;
  final String searchQuery;
  final ValueChanged<String>? onSearchChanged;
  final String selectedLanguage;
  final Map<String, dynamic>? translatedJob;
  final bool translationLoading;
  final bool translationFailed;
  final VoidCallback? onRetryTranslation;
  final bool newRegistration;
  final Map<String, dynamic>? selectedJob;
  final Function(Map<String, dynamic>) onSelectJob;
  final ValueChanged<Map<String, dynamic>> onEvaluateJob;
  final List<Map<String, dynamic>> linkedRoles;
  final ValueChanged<List<Map<String, dynamic>>>? onCompareRoles;
  final String Function(String) translate;
  final Color primary;
  final Color textDark;
  final Color textLight;
  final String selectedCategory;
  final ValueChanged<String> onCategoryChanged;
  final List<String> companyOptions;
  final String selectedCompany;
  final ValueChanged<String> onCompanyChanged;

  const UserJobFeedTab({
    super.key,
    required this.userName,
    this.profilePhotoBytes,
    this.avatarStyle = 'person',
    this.events = const [],
    this.eventsLoading = false,
    this.eventsLoadError,
    this.onRetryEvents,
    required this.availableJobs,
    this.jobsLoading = false,
    this.jobLoadError,
    this.onRetryJobs,
    this.hasMoreJobs = false,
    this.loadingMoreJobs = false,
    this.onLoadMoreJobs,
    this.interestLabels = const [],
    this.preferredOccupation = '',
    this.searchController,
    this.searchQuery = '',
    this.onSearchChanged,
    this.selectedLanguage = 'English',
    this.translatedJob,
    this.translationLoading = false,
    this.translationFailed = false,
    this.onRetryTranslation,
    this.newRegistration = false,
    required this.selectedJob,
    required this.onSelectJob,
    required this.onEvaluateJob,
    this.linkedRoles = const [],
    this.onCompareRoles,
    required this.translate,
    required this.primary,
    required this.textDark,
    required this.textLight,
    this.selectedCategory = PesoJobCategories.all,
    this.onCategoryChanged = _ignoreCategoryChange,
    this.companyOptions = const [],
    this.selectedCompany = '',
    this.onCompanyChanged = _ignoreCategoryChange,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < pesoCompactBreakpoint;
    final medium = screenWidth < pesoExpandedBreakpoint;
    final normalizedCompanies =
        companyOptions
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final selectedCompany = normalizedCompanies.contains(this.selectedCompany)
        ? this.selectedCompany
        : '';
    final suggestedCount = availableJobs
        .where((job) => job['suggestedForInterest'] == true)
        .length;
    final suggestedJobs = availableJobs
        .where((job) => job['suggestedForInterest'] == true)
        .toList(growable: false);
    final featuredJobs =
        (suggestedJobs.isNotEmpty ? suggestedJobs : availableJobs)
            .take(4)
            .toList(growable: false);
    final featuredIds = featuredJobs
        .map((job) => job['id'] ?? job['title'])
        .toSet();
    final gridJobs = availableJobs
        .where((job) => !featuredIds.contains(job['id'] ?? job['title']))
        .toList(growable: false);
    final vacancyJobs = gridJobs.isNotEmpty ? gridJobs : availableJobs;
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? 16 : (medium ? 24 : 50)),
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FadeSlideEntrance(
                  delay: 0,
                  child: _buildHeroBanner(context, compact),
                ),
                const SizedBox(height: 12),
                if (jobsLoading || jobLoadError != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      key: const ValueKey('job-feed-service-status'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: jobsLoading
                            ? colors.surfaceContainerLow
                            : colors.errorContainer,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: jobsLoading
                              ? colors.outlineVariant
                              : colors.error,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (jobsLoading)
                            const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            )
                          else
                            Icon(Icons.cloud_off_outlined, color: colors.error),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              jobsLoading
                                  ? 'Loading published PESO vacancies...'
                                  : jobLoadError!,
                              style: TextStyle(
                                color: jobsLoading
                                    ? colors.onSurface
                                    : colors.onErrorContainer,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ),
                          if (!jobsLoading && onRetryJobs != null)
                            TextButton.icon(
                              key: const ValueKey('retry-peso-jobs'),
                              onPressed: onRetryJobs,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackFields = constraints.maxWidth < 560;
                    final searchField = TextField(
                      key: const Key('all-jobs-search'),
                      controller: searchController,
                      onChanged: onSearchChanged,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: selectedLanguage == 'English'
                            ? 'Search job title, skill, or company'
                            : 'Hanapin ang trabaho, kasanayan, o kumpanya',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: colors.primary,
                        ),
                        suffixIcon: searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear job search',
                                onPressed: () {
                                  searchController?.clear();
                                  onSearchChanged?.call('');
                                },
                                icon: const Icon(Icons.close_rounded),
                              )
                            : null,
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    );
                    final Widget? companyField = normalizedCompanies.isEmpty
                        ? null
                        : ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: stackFields ? double.infinity : 220,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  key: const Key('user-job-company-filter'),
                                  isExpanded: true,
                                  value: selectedCompany,
                                  icon: Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: colors.primary,
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: '',
                                      child: Text('All companies'),
                                    ),
                                    for (final company in normalizedCompanies)
                                      DropdownMenuItem(
                                        value: company,
                                        child: Text(
                                          company,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (company) =>
                                      onCompanyChanged(company ?? ''),
                                ),
                              ),
                            ),
                          );
                    return Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: stackFields
                          ? Column(
                              children: [
                                Row(children: [Expanded(child: searchField)]),
                                if (companyField != null) ...[
                                  const SizedBox(height: 8),
                                  companyField,
                                ],
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(child: searchField),
                                if (companyField != null) ...[
                                  const SizedBox(width: 10),
                                  companyField,
                                ],
                              ],
                            ),
                    );
                  },
                ),
                if (searchQuery.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${availableJobs.length} active job ${availableJobs.length == 1 ? 'result' : 'results'} across all categories (AI match not required)',
                    style: TextStyle(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          localizedJobHeading(
                            searchQuery.isNotEmpty
                                ? 'SEARCH RESULTS'
                                : suggestedCount > 0
                                ? 'CAREER PATHS TO EXPLORE'
                                : 'CAREER PATHS',
                            selectedLanguage,
                          ).toUpperCase(),
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          selectedLanguage == 'English'
                              ? 'Tap a box to filter search'
                              : 'Pindutin ang kahon para i-filter',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (searchQuery.isEmpty &&
                    preferredOccupation.trim().isNotEmpty) ...[
                  Text(
                    suggestedCount > 0
                        ? selectedLanguage == 'Tagalog'
                              ? 'May $suggestedCount na nakapaskil na posisyong kaugnay ng iyong interes: $preferredOccupation. Hindi ito garantiya na kuwalipikado ka; suriin ang mga kailangan ng employer.'
                              : selectedLanguage == 'Taglish'
                              ? 'May $suggestedCount published role(s) na related sa interests mo: $preferredOccupation. Check pa rin ang employer requirements.'
                              : 'Showing $suggestedCount published role(s) related to your stated interests: $preferredOccupation. Recommendations are not proof of eligibility; check each employer’s requirements.'
                        : selectedLanguage == 'Tagalog'
                        ? 'Wala pang nakapaskil na posisyong direktang tumutugma sa $preferredOccupation. Maaari mong tingnan ang iba pang trabaho o maghanap ayon sa posisyon.'
                        : selectedLanguage == 'Taglish'
                        ? 'Wala pang posted roles na match sa $preferredOccupation. Browse muna ng ibang jobs o search ng specific role.'
                        : 'No currently published positions directly match your preferred work ($preferredOccupation). Browse other openings below or search by role; we will not invent vacancies.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  if (interestLabels.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: interestLabels
                          .map(
                            (interest) => Chip(
                              avatar: Icon(
                                Icons.favorite_border_rounded,
                                size: 16,
                                color: colors.primary,
                              ),
                              label: Text(interest),
                              visualDensity: VisualDensity.compact,
                              backgroundColor: context.pesoSoftGreen,
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 14),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _careerChip(
                      context: context,
                      label: selectedLanguage == 'English'
                          ? 'Match jobs'
                          : localizedJobHeading('All jobs', selectedLanguage),
                      icon: Icons.grid_view_rounded,
                      selected: selectedCategory == PesoJobCategories.all,
                      onSelected: () =>
                          onCategoryChanged(PesoJobCategories.all),
                    ),
                    _careerChip(
                      context: context,
                      label: selectedLanguage == 'English'
                          ? 'Walk-in'
                          : localizedJobHeading(
                              'Walk-in Application',
                              selectedLanguage,
                            ),
                      icon: Icons.directions_walk_rounded,
                      selected:
                          selectedCategory ==
                          PesoJobCategories.walkInApplication,
                      onSelected: () => onCategoryChanged(
                        PesoJobCategories.walkInApplication,
                      ),
                    ),
                    _careerChip(
                      context: context,
                      label: selectedLanguage == 'English'
                          ? 'Local Hiring'
                          : localizedJobHeading(
                              'Local Recruitment Activity',
                              selectedLanguage,
                            ),
                      icon: Icons.handshake_outlined,
                      selected:
                          selectedCategory ==
                          PesoJobCategories.localRecruitmentActivity,
                      onSelected: () => onCategoryChanged(
                        PesoJobCategories.localRecruitmentActivity,
                      ),
                    ),
                    _careerChip(
                      context: context,
                      label: selectedLanguage == 'English'
                          ? 'SEAP'
                          : localizedJobHeading(
                              'SEAP Program',
                              selectedLanguage,
                            ),
                      icon: Icons.school_outlined,
                      selected: selectedCategory == PesoJobCategories.seap,
                      onSelected: () =>
                          onCategoryChanged(PesoJobCategories.seap),
                    ),
                    _careerChip(
                      context: context,
                      label: selectedLanguage == 'English'
                          ? 'GIP'
                          : localizedJobHeading(
                              'Government Internship Program (GIP)',
                              selectedLanguage,
                            ),
                      icon: Icons.account_balance_outlined,
                      selected: selectedCategory == PesoJobCategories.gip,
                      onSelected: () =>
                          onCategoryChanged(PesoJobCategories.gip),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (availableJobs.isEmpty)
                  SizedBox(
                    height: 220,
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.event_busy_outlined,
                            size: 30,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            selectedCategory ==
                                    PesoJobCategories.localRecruitmentActivity
                                ? selectedLanguage == 'Tagalog'
                                      ? 'Wala pang kumpirmadong aktibong lokal na recruitment ngayon.'
                                      : selectedLanguage == 'Taglish'
                                      ? 'Wala pang confirmed active local recruitment ngayon.'
                                      : 'No confirmed active local recruitment activities at the moment.'
                                : selectedLanguage == 'Tagalog'
                                ? 'Wala pang aktibong trabaho sa kategoryang ito.'
                                : selectedLanguage == 'Taglish'
                                ? 'Wala pang active jobs sa category na ito.'
                                : 'No active jobs in this category yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (selectedCategory ==
                              PesoJobCategories.localRecruitmentActivity) ...[
                            const SizedBox(height: 7),
                            Text(
                              '2020 PESO LRA PDF is a historical reference, not a confirmed open recruitment event.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _openPublicPdfSource(
                                'https://dev.montalban.gov.ph/wp-content/uploads/2020/07/PARA-SA-MONTALBENO.pdf',
                              ),
                              icon: const Icon(Icons.open_in_new_rounded),
                              label: const Text(
                                'View historical LRA source PDF',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (featuredJobs.isNotEmpty) ...[
                  FadeSlideEntrance(
                    delay: 200,
                    child: SizedBox(
                      height: compact
                          ? ((featuredJobs.length + 2) ~/ 3) * 180.0
                          : (medium ? 198 : 226),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final cardWidth = compact
                              ? constraints.maxWidth / 3 - 8
                              : (medium ? 164.0 : 242.0);
                          return FeaturedOpportunitiesCarousel(
                            itemCount: featuredJobs.length,
                            gridColumns: compact ? 3 : null,
                            itemBuilder: (context, index) {
                              final job = featuredJobs[index];
                              final categoryLabel = switch (job['category']) {
                                PesoJobCategories.walkInApplication =>
                                  'Walk-in Application',
                                PesoJobCategories.localRecruitmentActivity =>
                                  'Local Recruitment',
                                PesoJobCategories.seap => 'SEAP',
                                PesoJobCategories.gip => 'GIP',
                                _ => 'New posting',
                              };
                              final logoUrl = (job['logoUrl']?.toString() ?? '')
                                  .trim();
                              final logoAsset =
                                  PesoEmployerBranding.logoAssetForJob(job);
                              final isSelected = selectedJob == job;
                              final rawMatch = job['match'];
                              final matchScore =
                                  rawMatch is num &&
                                      rawMatch >= 0 &&
                                      rawMatch <= 100
                                  ? rawMatch.round()
                                  : 0;
                              final bool isTopMatch = matchScore >= 90;
                              final featuredStatus = matchScore > 0
                                  ? isTopMatch
                                        ? 'Top match'
                                        : 'Recommended'
                                  : job['roleRequirementsToReview'] == true
                                  ? 'Review reqs'
                                  : job['trainingPathway'] == true
                                  ? 'Training'
                                  : job['transferableCareer'] == true
                                  ? 'Skills fit'
                                  : job['careerFieldToExplore'] == true
                                  ? 'Explore'
                                  : job['suggestedForInterest'] == true
                                  ? 'Matched'
                                  : localizedJobHeading(
                                      'New posting',
                                      selectedLanguage,
                                    );
                              return HoverGlow(
                                borderRadius: BorderRadius.circular(18),
                                child: PesoHoverLift(
                                  child: GestureDetector(
                                    onTap: () => _showJobDetails(context, job),
                                    child: AnimatedContainer(
                                      key: ValueKey<String>(
                                        'job-feed-match-card-${job['id']?.toString() ?? index.toString()}',
                                      ),
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      width: cardWidth,
                                      margin: EdgeInsets.only(
                                        right: compact ? 8 : 12,
                                        bottom: 14,
                                        top: compact ? 4 : 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: isSelected
                                              ? primary
                                              : colors.outlineVariant,
                                          width: isSelected ? 2 : 1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: isSelected
                                                ? primary.withValues(
                                                    alpha: 0.16,
                                                  )
                                                : Colors.black.withValues(
                                                    alpha: context.isPesoDark
                                                        ? 0.18
                                                        : 0.06,
                                                  ),
                                            blurRadius: isSelected ? 22 : 14,
                                            offset: const Offset(0, 6),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(17),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: compact ? 3 : 5,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  PesoNetworkImage(
                                                    imageUrl: job['image']
                                                        ?.toString(),
                                                    fallbackAsset:
                                                        job['imageFallback']
                                                            ?.toString() ??
                                                        PesoImageAssets.jobFallbackFor(
                                                          job,
                                                        ),
                                                    fit: BoxFit.cover,
                                                  ),
                                                  Container(
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        begin:
                                                            Alignment.topCenter,
                                                        end: Alignment
                                                            .bottomCenter,
                                                        colors: [
                                                          Colors.transparent,
                                                          Colors.black
                                                              .withValues(
                                                                alpha: 0.8,
                                                              ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                  if (logoUrl.isNotEmpty ||
                                                      logoAsset != null)
                                                    Positioned(
                                                      bottom: 12,
                                                      right: 12,
                                                      child: Container(
                                                        width:
                                                            logoAsset ==
                                                                PesoEmployerBranding
                                                                    .puregoldLogoAsset
                                                            ? 88
                                                            : 50,
                                                        height: 50,
                                                        padding:
                                                            const EdgeInsets.all(
                                                              5,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                12,
                                                              ),
                                                        ),
                                                        child: PesoEmployerLogo(
                                                          company:
                                                              job['company']
                                                                  ?.toString() ??
                                                              job['title']
                                                                  ?.toString(),
                                                          logoUrl: logoUrl,
                                                          size: 24,
                                                        ),
                                                      ),
                                                    ),
                                                  if (job['category'] != null)
                                                    Positioned(
                                                      top: medium ? 8 : 15,
                                                      left: medium ? 8 : 15,
                                                      child: Container(
                                                        constraints:
                                                            BoxConstraints(
                                                              maxWidth: medium
                                                                  ? 88
                                                                  : 190,
                                                            ),
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 6,
                                                              vertical: 4,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.94,
                                                              ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                14,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          categoryLabel,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: Color(
                                                              0xFF236349,
                                                            ),
                                                            fontSize: medium
                                                                ? 8
                                                                : 11,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  Positioned(
                                                    top: medium ? 8 : 15,
                                                    right: medium ? 8 : 15,
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            20,
                                                          ),
                                                      child: RepaintBoundary(
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 4,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: const Color(
                                                              0xFF17352B,
                                                            ),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  20,
                                                                ),
                                                            border: Border.all(
                                                              color: Colors
                                                                  .white
                                                                  .withValues(
                                                                    alpha: 0.3,
                                                                  ),
                                                            ),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              if (!medium) ...[
                                                                Icon(
                                                                  Icons
                                                                      .auto_awesome,
                                                                  color:
                                                                      isTopMatch
                                                                      ? Colors
                                                                            .amberAccent
                                                                      : Colors
                                                                            .white,
                                                                  size: 14,
                                                                ),
                                                                const SizedBox(
                                                                  width: 5,
                                                                ),
                                                              ],
                                                              Text(
                                                                featuredStatus,
                                                                style: TextStyle(
                                                                  color:
                                                                      isTopMatch
                                                                      ? Colors
                                                                            .amberAccent
                                                                      : Colors
                                                                            .white,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  fontSize:
                                                                      medium
                                                                      ? 8
                                                                      : 12,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Expanded(
                                              flex: compact ? 5 : 4,
                                              child: Padding(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: compact
                                                      ? 7
                                                      : (medium ? 8 : 12),
                                                  vertical: compact
                                                      ? 5
                                                      : (medium ? 5 : 12),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Text(
                                                      localizedNoticeTitle(
                                                        job['title']
                                                                ?.toString() ??
                                                            '',
                                                        selectedLanguage,
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: compact
                                                            ? 10
                                                            : (medium
                                                                  ? 13
                                                                  : 15),
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        color: colors.onSurface,
                                                        height: 1.2,
                                                      ),
                                                      maxLines: medium ? 1 : 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                    Row(
                                                      children: [
                                                        Icon(
                                                          Icons.business,
                                                          size: 14,
                                                          color: colors
                                                              .onSurfaceVariant,
                                                        ),
                                                        const SizedBox(
                                                          width: 5,
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            job['company'],
                                                            style: TextStyle(
                                                              fontSize: compact
                                                                  ? 9
                                                                  : (medium
                                                                        ? 11
                                                                        : 14),
                                                              color: colors
                                                                  .onSurfaceVariant,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Container(
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal: 6,
                                                                  vertical: 3,
                                                                ),
                                                            decoration: BoxDecoration(
                                                              color: context
                                                                  .pesoSoftGreen,
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    12,
                                                                  ),
                                                            ),
                                                            child: Text(
                                                              matchScore > 0
                                                                  ? compact
                                                                        ? '+$matchScore%'
                                                                        : '$matchScore% Match'
                                                                  : 'PESO Verified',
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                color: context
                                                                    .pesoAccent,
                                                                fontSize:
                                                                    compact
                                                                    ? 8
                                                                    : (medium
                                                                          ? 8
                                                                          : 10),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Text(
                                                          'Details',
                                                          style: TextStyle(
                                                            color:
                                                                colors.primary,
                                                            fontSize: medium
                                                                ? 8
                                                                : 10,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                        Icon(
                                                          Icons
                                                              .arrow_forward_rounded,
                                                          size: medium
                                                              ? 11
                                                              : 14,
                                                          color: colors.primary,
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                if (hasMoreJobs)
                  Align(
                    alignment: Alignment.center,
                    child: FilledButton.tonalIcon(
                      onPressed: loadingMoreJobs ? null : onLoadMoreJobs,
                      icon: loadingMoreJobs
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more_rounded),
                      label: Text(
                        loadingMoreJobs
                            ? 'Loading more jobs...'
                            : 'Load more PESO jobs',
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                HoverGlow(
                  borderRadius: BorderRadius.circular(16),
                  child: _buildWalkInDeskCard(context),
                ),
                if (vacancyJobs.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _buildJobVacanciesSection(context, vacancyJobs, compact),
                ],
                const SizedBox(height: 28),
                HoverGlow(
                  borderRadius: BorderRadius.circular(20),
                  child: _buildUpcomingEventsCard(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroBanner(BuildContext context, bool compact) {
    final greeting = newRegistration
        ? selectedLanguage == 'Tagalog'
              ? 'Maligayang pagdating sa JobKonek, ${userName.split(" ")[0]}!'
              : selectedLanguage == 'Taglish'
              ? 'Welcome sa JobKonek, ${userName.split(" ")[0]}!'
              : 'Welcome to JobKonek, ${userName.split(" ")[0]}!'
        : translate('Welcome back, ${userName.split(" ")[0]}!');
    final description = selectedLanguage == 'English'
        ? 'Recommended PESO Montalban openings matched to your profile.'
        : 'Mga inirerekomendang trabaho sa PESO Montalban na tugma sa iyong profile.';
    return HoverGlow(
      borderRadius: BorderRadius.circular(16),
      glowColor: const Color(0xFF72D7A2),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 14 : 18,
          vertical: compact ? 12 : 15,
        ),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF78A88E), Color(0xFF176B49)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(13),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22115E3A),
              blurRadius: 14,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            SizedBox(
              width: compact ? 46 : 52,
              height: compact ? 46 : 52,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: compact ? 42 : 48,
                    height: compact ? 42 : 48,
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: ClipOval(
                      child: PesoProfileAvatar(
                        key: const Key('job-feed-profile-avatar'),
                        style: avatarStyle,
                        photoBytes: profilePhotoBytes,
                        radius: compact ? 19 : 22,
                      ),
                    ),
                  ),
                  Positioned(
                    right: compact ? 1 : 0,
                    bottom: compact ? 1 : 0,
                    child: Container(
                      key: const Key('job-feed-profile-online-dot'),
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: const Color(0xFF63D99A),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    greeting,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 16 : 18,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFFD7ECDD),
                      fontSize: compact ? 11 : 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _careerChip({
    required BuildContext context,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    final accent = context.pesoAccent;
    return HoverGlow(
      borderRadius: BorderRadius.circular(24),
      child: ChoiceChip(
        label: Text(label),
        avatar: Icon(icon, size: 18, color: selected ? Colors.white : accent),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onSelected(),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: selected ? Colors.white : context.pesoTextPrimary,
        ),
        selectedColor: accent,
        backgroundColor: context.pesoSurface,
        side: BorderSide(color: selected ? accent : context.pesoBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Widget _sectionHeading(
    BuildContext context,
    String title, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: context.pesoTextPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _buildWalkInDeskCard(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFF16734F),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.support_agent_rounded,
              color: Colors.white,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PESO Walk-in & LRA Desk',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  '2nd Flr, Montalban Municipal Hall · Mon–Fri, 8:00 AM–5:00 PM',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 7, color: colors.primary),
                SizedBox(width: 5),
                Text(
                  'Open',
                  style: TextStyle(
                    color: colors.onSecondaryContainer,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobVacanciesSection(
    BuildContext context,
    List<Map<String, dynamic>> jobs,
    bool compact,
  ) {
    return Container(
      key: const ValueKey('job-feed-vacancy-section'),
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        compact ? 14 : 20,
        16,
        compact ? 14 : 20,
        18,
      ),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: context.pesoBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.isPesoDark ? 0.12 : 0.06,
            ),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeading(
            context,
            'Job Vacancies',
            trailing: onLoadMoreJobs != null
                ? TextButton(
                    onPressed: loadingMoreJobs ? null : onLoadMoreJobs,
                    child: const Text('See all'),
                  )
                : Text(
                    selectedLanguage == 'English' ? 'See all' : 'Tingnan lahat',
                    style: TextStyle(
                      color: context.pesoAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
          ),
          Text(
            selectedLanguage == 'English'
                ? 'Open local roles in Montalban'
                : 'Mga bukas na lokal na trabaho sa Montalban',
            style: TextStyle(color: context.pesoTextSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 10.0;
              final columns = compact
                  ? 3
                  : constraints.maxWidth < 520
                  ? 1
                  : constraints.maxWidth < 600
                  ? 2
                  : 3;
              final cardWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final job in jobs)
                    SizedBox(
                      width: cardWidth,
                      child: _vacancyCard(context, job),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _vacancyCard(BuildContext context, Map<String, dynamic> job) {
    final compact = MediaQuery.sizeOf(context).width < pesoCompactBreakpoint;
    final category = job['category']?.toString() ?? '';
    final badge = category == PesoJobCategories.walkInApplication
        ? 'Walk-in'
        : category == PesoJobCategories.localRecruitmentActivity
        ? 'Local Recruitment'
        : 'PESO Verified';
    final title = localizedNoticeTitle(
      job['title']?.toString() ?? '',
      selectedLanguage,
    ).toUpperCase();
    final company = job['company']?.toString() ?? '';
    final logoUrl = (job['logoUrl']?.toString() ?? '').trim();
    return HoverGlow(
      borderRadius: BorderRadius.circular(13),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey<String>(
            'job-feed-vacancy-card-${job['id']?.toString() ?? job['title']?.toString() ?? ''}',
          ),
          borderRadius: BorderRadius.circular(13),
          onTap: () => _showJobDetails(context, job),
          child: Container(
            decoration: BoxDecoration(
              color: context.pesoRaisedSurface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: context.pesoBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 58,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PesoNetworkImage(
                        imageUrl: job['image']?.toString(),
                        fallbackAsset:
                            job['imageFallback']?.toString() ??
                            PesoImageAssets.jobFallbackFor(job),
                        fit: BoxFit.cover,
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x22000000), Color(0x66000000)],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 6,
                        left: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF176B49),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Open',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 7,
                        bottom: 5,
                        child: Container(
                          width: 26,
                          height: 26,
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: PesoEmployerLogo(
                            company: company,
                            logoUrl: logoUrl,
                            size: 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.pesoTextPrimary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.business_rounded,
                            size: 11,
                            color: context.pesoAccent,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              company,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.pesoTextSecondary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (compact)
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: context.pesoSoftGreen,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  category ==
                                          PesoJobCategories
                                              .localRecruitmentActivity
                                      ? 'Local'
                                      : category ==
                                            PesoJobCategories.walkInApplication
                                      ? 'Walk-in'
                                      : 'Verified',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.pesoAccent,
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const Spacer(),
                            Tooltip(
                              message: 'View details',
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 12,
                                color: context.pesoAccent,
                              ),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: context.pesoSoftGreen,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  badge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.pesoAccent,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Details',
                              style: TextStyle(
                                color: context.pesoAccent,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 13,
                              color: context.pesoAccent,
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
    );
  }

  Widget _buildUpcomingEventsCard(BuildContext context) {
    return PesoEventsCalendar(
      events: events,
      loading: eventsLoading,
      error: eventsLoadError,
      onRetry: onRetryEvents,
      primary: context.pesoAccent,
      textDark: context.pesoTextPrimary,
      textLight: context.pesoTextSecondary,
    );
  }

  Future<void> _showJobDetails(
    BuildContext context,
    Map<String, dynamic> job,
  ) async {
    onSelectJob(job);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _buildJobDetailsDialog(dialogContext, job),
    );
  }

  Widget _buildJobDetailsDialog(
    BuildContext context,
    Map<String, dynamic> job,
  ) {
    final size = MediaQuery.sizeOf(context);
    final colors = Theme.of(context).colorScheme;
    final compact = size.width < pesoCompactBreakpoint;
    final isCurrentJob = selectedJob == job;
    final currentTranslation = isCurrentJob ? translatedJob : null;
    final currentTranslationLoading = isCurrentJob && translationLoading;
    final currentTranslationFailed = isCurrentJob && translationFailed;
    final requirements = job['reqs'] is List
        ? job['reqs'] as List<dynamic>
        : const <dynamic>[];
    final translatedRequirements = currentTranslation?['requirements'];
    final displayedRequirements =
        selectedLanguage != 'English' &&
            translatedRequirements is List &&
            translatedRequirements.length == requirements.length
        ? translatedRequirements
        : requirements;
    final title = job['title']?.toString() ?? '';
    final company = job['company']?.toString() ?? '';
    final description = job['description']?.toString() ?? '';
    final displayedTitle = selectedLanguage == 'English'
        ? title
        : currentTranslation?['title']?.toString() ??
              localizedNoticeTitle(title, selectedLanguage);
    final displayedDescription = selectedLanguage == 'English'
        ? description
        : currentTranslation?['description']?.toString() ??
              localizedNoticeDescription(description, selectedLanguage);
    final dialogWidth = (size.width - 32).clamp(0, 960).toDouble();
    final infoBadges = <Widget>[
      _buildInfoBadge(
        context,
        Icons.location_on_rounded,
        localizedJobHeading(
          job['location']?.toString() ?? '',
          selectedLanguage,
        ),
        compact: compact,
      ),
      _buildInfoBadge(
        context,
        Icons.work_rounded,
        localizedJobHeading(job['type']?.toString() ?? '', selectedLanguage),
        compact: compact,
      ),
      _buildInfoBadge(
        context,
        Icons.people_rounded,
        job['isPublicPdfListing'] == true
            ? job['listingLabel']?.toString() ?? 'Multiple roles'
            : '${job['vacancies'] ?? 'Not specified'} Slots',
        compact: compact,
      ),
      if ((job['salary']?.toString() ?? '').trim().isNotEmpty)
        _buildInfoBadge(
          context,
          Icons.payments_outlined,
          job['salary'].toString(),
          compact: compact,
        ),
      if (job['category'] != null) ...[
        _buildInfoBadge(
          context,
          Icons.category_outlined,
          localizedJobHeading(
            PesoJobCategories.labelWithShortName(job['category']?.toString()),
            selectedLanguage,
          ),
          compact: compact,
        ),
        _buildInfoBadge(
          context,
          Icons.schedule_rounded,
          localizedJobHeading(
            PesoJobCategories.expiryText(job),
            selectedLanguage,
          ),
          compact: compact,
        ),
      ],
    ];

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: compact ? 8 : 24,
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: dialogWidth,
        height: size.height * (compact ? 0.9 : 0.74),
        child: Column(
          children: [
            SizedBox(
              height: compact ? 120 : 230,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PesoNetworkImage(
                    imageUrl: job['image']?.toString(),
                    fallbackAsset:
                        job['imageFallback']?.toString() ??
                        PesoImageAssets.jobFallbackFor(job),
                    fit: BoxFit.cover,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x22000000), Color(0xD9000000)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: compact ? 16 : 28,
                    right: 64,
                    bottom: compact ? 16 : 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: PesoEmployerLogo(
                                company: company,
                                logoUrl: job['logoUrl']?.toString(),
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                company,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          displayedTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 21 : 29,
                            fontWeight: FontWeight.w900,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton.filledTonal(
                      tooltip: 'Close job details',
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.92),
                        foregroundColor: const Color(0xFF24483A),
                      ),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(compact ? 10 : 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final children = compact
                            ? infoBadges
                                  .map(
                                    (badge) => SizedBox(
                                      width: (constraints.maxWidth - 6) / 2,
                                      child: badge,
                                    ),
                                  )
                                  .toList()
                            : infoBadges;
                        return Wrap(
                          spacing: compact ? 6 : 8,
                          runSpacing: compact ? 6 : 8,
                          children: children,
                        );
                      },
                    ),
                    SizedBox(height: compact ? 12 : 24),
                    Text(
                      localizedJobHeading('Role Description', selectedLanguage),
                      style: TextStyle(
                        fontSize: compact ? 16 : 20,
                        fontWeight: FontWeight.w900,
                        color: colors.onSurface,
                      ),
                    ),
                    SizedBox(height: compact ? 5 : 10),
                    Text(
                      displayedDescription,
                      style: TextStyle(
                        fontSize: compact ? 12 : 16,
                        color: colors.onSurfaceVariant,
                        height: compact ? 1.35 : 1.65,
                      ),
                    ),
                    if (selectedLanguage != 'English') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(
                            Icons.translate_rounded,
                            size: 18,
                            color: Color(0xFF236349),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              currentTranslationLoading
                                  ? 'Translating the selected listing...'
                                  : currentTranslation != null
                                  ? 'Translated for reading; original English remains authoritative.'
                                  : 'Some employer-provided details may remain in English.',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          if (currentTranslationFailed &&
                              onRetryTranslation != null)
                            TextButton(
                              onPressed: onRetryTranslation,
                              child: const Text('Retry'),
                            ),
                        ],
                      ),
                    ],
                    if (job['isPublicPdfListing'] == true) ...[
                      SizedBox(height: compact ? 10 : 18),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(compact ? 10 : 16),
                        decoration: BoxDecoration(
                          color: colors.tertiaryContainer,
                          border: Border.all(color: colors.outlineVariant),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Public source listing — current availability not confirmed',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            SizedBox(height: compact ? 5 : 8),
                            Text(
                              job['availabilityNote']?.toString() ?? 'Confirm current availability with PESO Montalban before applying.',
                            ),
                            SizedBox(height: compact ? 5 : 8),
                            Text(
                              'Source: ${job['sourceTitle'] ?? 'PESO Montalban PDF'} · pages ${job['sourcePageStart'] ?? 1}–${job['sourcePageEnd'] ?? 1}',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _openPublicPdfSource(
                                job['sourceUrl']?.toString(),
                              ),
                              icon: const Icon(Icons.open_in_new_rounded),
                              label: const Text('Open official source PDF'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (job['aiListingKind'] == 'notice') ...[
                      SizedBox(height: compact ? 12 : 20),
                      NoticeRoleSelector(
                        roles: linkedRoles,
                        onView: (role) {
                          Navigator.of(context).pop();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted) {
                              _showJobDetails(context, role);
                            }
                          });
                        },
                        onEvaluate: onEvaluateJob,
                        onCompare: onCompareRoles,
                      ),
                    ],
                    SizedBox(height: compact ? 12 : 24),
                    Text(
                      job['aiListingKind'] == 'notice'
                          ? 'Notice-level qualifications (not role-verified)'
                          : localizedJobHeading(
                              'AI Extracted Requirements',
                              selectedLanguage,
                            ),
                      style: TextStyle(
                        fontSize: compact ? 16 : 20,
                        fontWeight: FontWeight.w900,
                        color: colors.onSurface,
                      ),
                    ),
                    SizedBox(height: compact ? 7 : 12),
                    Wrap(
                      spacing: compact ? 6 : 10,
                      runSpacing: compact ? 6 : 10,
                      children: displayedRequirements
                          .map(
                            (requirement) => _buildReqChip(
                              context,
                              '$requirement',
                              compact: compact,
                            ),
                          )
                          .toList(),
                    ),
                    SizedBox(height: compact ? 12 : 24),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onEvaluateJob(job);
                        },
                        icon: const Icon(Icons.auto_awesome_rounded),
                        label: const Text('Evaluate Job Qualification'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoBadge(
    BuildContext context,
    IconData icon,
    String text, {
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: compact ? 7 : 10,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: compact ? 14 : 16, color: colors.onSurfaceVariant),
          SizedBox(width: compact ? 5 : 8),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 11 : 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReqChip(
    BuildContext context,
    String label, {
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: compact ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle,
            size: compact ? 15 : 18,
            color: colors.tertiary,
          ),
          SizedBox(width: compact ? 5 : 8),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 11 : 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cancellable, reduced-motion-aware entrance shared across user tabs.
class FadeSlideEntrance extends StatelessWidget {
  const FadeSlideEntrance({
    super.key,
    required this.child,
    required this.delay,
  });

  final Widget child;
  final int delay;

  @override
  Widget build(BuildContext context) {
    return AnimatedEntrance(
      delay: delay.clamp(0, 300),
      duration: const Duration(milliseconds: 300),
      beginOffset: const Offset(0, 0.025),
      child: child,
    );
  }
}

/// Horizontal featured opportunities with real previous/next controls.
/// The list remains touch/swipe and trackpad scrollable.
class FeaturedOpportunitiesCarousel extends StatefulWidget {
  const FeaturedOpportunitiesCarousel({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.gridColumns,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int? gridColumns;

  @override
  State<FeaturedOpportunitiesCarousel> createState() =>
      _FeaturedOpportunitiesCarouselState();
}

class _FeaturedOpportunitiesCarouselState
    extends State<FeaturedOpportunitiesCarousel> {
  final ScrollController _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateArrowState);
  }

  void _updateArrowState() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_updateArrowState);
    _controller.dispose();
    super.dispose();
  }

  void _scroll(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final distance = position.viewportDimension * 0.85;
    final next = (_controller.offset + direction * distance).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _controller.animateTo(
      next.toDouble(),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.gridColumns != null) {
      return GridView.builder(
        key: const Key('job-feed-match-grid'),
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: widget.itemCount,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: widget.gridColumns!,
          childAspectRatio: 0.62,
        ),
        itemBuilder: widget.itemBuilder,
      );
    }

    final canPrevious =
        _controller.hasClients &&
        _controller.offset > _controller.position.minScrollExtent + 1;
    final canNext =
        _controller.hasClients &&
        _controller.offset < _controller.position.maxScrollExtent - 1;
    return Stack(
      children: [
        ListView.builder(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          itemCount: widget.itemCount,
          itemBuilder: widget.itemBuilder,
        ),
        if (canPrevious)
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton.filledTonal(
              tooltip: 'Previous featured opportunities',
              onPressed: () => _scroll(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
          ),
        if (canNext)
          Align(
            alignment: Alignment.centerRight,
            child: IconButton.filledTonal(
              tooltip: 'Next featured opportunities',
              onPressed: () => _scroll(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ),
      ],
    );
  }
}
