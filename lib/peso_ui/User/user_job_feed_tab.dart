import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../../peso_models/job_posting.dart';
import '../../peso_logic/job_listing_localization.dart';
import '../../peso_logic/qualification_decision.dart';
import 'notice_role_selector.dart';
import '../Reusable_Designs/responsive_layout.dart';
import '../Reusable_Designs/animated_entrance.dart';
import '../Reusable_Designs/peso_premium_ui.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/facebook_source_badge.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import '../Reusable_Designs/peso_events_calendar.dart';
import 'user_profile_avatar.dart';
import 'user_vacancies_tab.dart';
import '../../peso_models/peso_desk.dart';

void _ignoreCategoryChange(String category) {}

/// The most recently built job feed. An open job-details dialog listens to
/// this so that a translation (or selection) that arrives after the dialog
/// was opened is shown immediately instead of a stale snapshot.
final ValueNotifier<UserJobFeedTab?> _latestJobFeed =
    ValueNotifier<UserJobFeedTab?>(null);

/// Lets another tab (Vacancies) keep an open job-details pop-up up to date,
/// for example when a translation arrives after it was opened.
void publishJobFeedForDialogs(UserJobFeedTab feed) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _latestJobFeed.value = feed;
  });
}

/// Jobs may be re-created on reload, so compare by id, not object identity.
bool _isSameJob(Map<String, dynamic>? a, Map<String, dynamic> b) {
  if (a == null) return false;
  if (identical(a, b)) return true;
  final idA = a['id']?.toString() ?? '';
  return idA.isNotEmpty && idA == (b['id']?.toString() ?? '');
}

class _DeferredJobDetailsDialog extends StatefulWidget {
  const _DeferredJobDetailsDialog({
    required this.contentBuilder,
    required this.compact,
  });

  final WidgetBuilder contentBuilder;
  final bool compact;

  @override
  State<_DeferredJobDetailsDialog> createState() =>
      _DeferredJobDetailsDialogState();
}

class _DeferredJobDetailsDialogState extends State<_DeferredJobDetailsDialog> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.contentBuilder(context);

    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: widget.compact ? 8 : 24,
      ),
      child: SizedBox(
        width: (size.width - 32).clamp(0, 960).toDouble(),
        height: size.height * (widget.compact ? 0.9 : 0.74),
        child: const Center(
          child: CircularProgressIndicator(
            key: ValueKey('job-details-opening'),
          ),
        ),
      ),
    );
  }
}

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
  final String? profilePhotoUrl;
  final String avatarStyle;
  final List<Map<String, dynamic>> events;
  final bool eventsLoading;
  final String? eventsLoadError;
  final VoidCallback? onRetryEvents;
  final List<Map<String, dynamic>> availableJobs;
  final bool jobsLoading;
  final String? jobLoadError;
  final VoidCallback? onRetryJobs;
  final VoidCallback? onSeeAllVacancies;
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
    this.profilePhotoUrl,
    this.avatarStyle = 'person',
    this.events = const [],
    this.eventsLoading = false,
    this.eventsLoadError,
    this.onRetryEvents,
    required this.availableJobs,
    this.jobsLoading = false,
    this.jobLoadError,
    this.onRetryJobs,
    this.onSeeAllVacancies,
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
    // Publish this build to any open details dialog after the frame, so the
    // dialog never rebuilds during this widget's own build phase.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _latestJobFeed.value = this;
    });
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < pesoCompactBreakpoint;
    final medium = screenWidth < pesoExpandedBreakpoint;
    final hasHistoricalListings = availableJobs.any(
      (job) => job['isHistoricalListing'] == true,
    );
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
    // Once the jobs are scored against the saved NSRP Form and resume,
    // "Match" lists the jobs named in the applicant's preferred occupation
    // first, then the work of the part VII skills they ticked, then any other
    // job at 50% and up. "Job Vacancies" below lists everything else.
    final scored = searchQuery.trim().isEmpty &&
        availableJobs.any((job) => job['qualificationScore'] is int);
    int scoreOf(Map<String, dynamic> job) =>
        job['qualificationScore'] is int ? job['qualificationScore'] as int : -1;
    final matchedJobs = scored
        ? (availableJobs.where(jobIsInMatchFeed).toList()
            ..sort((a, b) {
              final group = matchFeedGroup(a).compareTo(matchFeedGroup(b));
              return group != 0 ? group : scoreOf(b).compareTo(scoreOf(a));
            }))
        : const <Map<String, dynamic>>[];
    final featuredJobs = scored
        ? matchedJobs
        : (suggestedJobs.isNotEmpty ? suggestedJobs : availableJobs)
              .take(4)
              .toList(growable: false);
    final featuredIds = featuredJobs
        .map((job) => job['id'] ?? job['title'])
        .toSet();
    final gridJobs = availableJobs
        .where((job) => !featuredIds.contains(job['id'] ?? job['title']))
        .toList(growable: false);
    final vacancyJobs = scored
        ? gridJobs.take(9).toList(growable: false)
        : (gridJobs.isNotEmpty ? gridJobs : availableJobs)
              .take(9)
              .toList(growable: false);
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
                  child: _buildHeroBanner(
                    context,
                    compact,
                    hasHistoricalListings,
                  ),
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
                if (hasHistoricalListings) ...[
                  Container(
                    key: const ValueKey('historical-job-feed-notice'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.tertiaryContainer,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.history_rounded,
                          color: colors.onTertiaryContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            selectedLanguage == 'English'
                                ? 'These are historical PESO source listings, not confirmed current openings. Contact PESO Montalban before travelling or applying. Applications are disabled; profile evaluation is available for reference only.'
                                : 'Mga lumang PESO source listing ito at hindi kumpirmadong bukas pa ngayon. Makipag-ugnayan muna sa PESO Montalban bago bumiyahe o mag-apply. Naka-disable ang aplikasyon; maaari pa ring i-evaluate ang profile bilang gabay lamang.',
                            style: TextStyle(
                              color: colors.onTertiaryContainer,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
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
                    hasHistoricalListings
                        ? '${availableJobs.length} historical PESO source ${availableJobs.length == 1 ? 'listing' : 'listings'}'
                        : '${availableJobs.length} active job ${availableJobs.length == 1 ? 'result' : 'results'} across all categories (AI match not required)',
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
                            hasHistoricalListings && searchQuery.isEmpty
                                ? 'HISTORICAL SOURCE LISTINGS'
                                : searchQuery.isNotEmpty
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
                    hasHistoricalListings
                        ? selectedLanguage == 'Tagalog'
                              ? 'Mga dating PESO source listing ang ipinapakita. Hindi kumpirmado kung bukas pa ang mga posisyon; makipag-ugnayan muna sa PESO Montalban.'
                              : selectedLanguage == 'Taglish'
                              ? 'Historical PESO source listings ang ipinapakita. Hindi pa confirmed kung open pa; contact PESO Montalban muna.'
                              : 'Historical PESO source listings are shown below; current availability is unconfirmed. Contact PESO Montalban before applying.'
                        : suggestedCount > 0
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
                if (scored) ...[
                  Text(
                    key: const Key('job-feed-match-heading'),
                    matchedJobs.isEmpty
                        ? 'No job matches your preferred occupation, checked '
                              'skills or a 50% score yet. See the job '
                              'vacancies below.'
                        : 'Match — ${matchedJobs.length} '
                              'job${matchedJobs.length == 1 ? '' : 's'} for your '
                              'preferred occupation, checked skills or 50% '
                              'and up',
                    style: TextStyle(
                      color: matchedJobs.isEmpty
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                      fontSize: matchedJobs.isEmpty ? 13 : 16,
                      fontWeight: matchedJobs.isEmpty
                          ? FontWeight.w600
                          : FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (featuredJobs.isNotEmpty) ...[
                  FadeSlideEntrance(
                    delay: 200,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const cardSpacing = 8.0;
                        final cardWidth = compact
                            ? (constraints.maxWidth - cardSpacing * 3) / 3
                            : (medium ? 214.0 : 264.0);
                        final mobileRowHeight = cardWidth / 0.72 + 18;
                        return SizedBox(
                          height: compact
                              ? mobileRowHeight
                              : (medium ? 250 : 262),
                          child: FeaturedOpportunitiesCarousel(
                            itemCount: featuredJobs.length,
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
                              final logoUrl = pesoJobLogoUrl(job);
                              final logoAsset =
                                  PesoEmployerBranding.logoAssetForJob(job);
                              final isSelected = selectedJob == job;
                              final rawMatch =
                                  job['qualificationScore'] ?? job['match'];
                              final matchScore =
                                  rawMatch is num &&
                                      rawMatch >= 0 &&
                                      rawMatch <= 100
                                  ? rawMatch.round()
                                  : 0;
                              final bool isTopMatch = matchScore >= 90;
                              final isHistorical =
                                  job['isHistoricalListing'] == true;
                              final featuredStatus = isHistorical
                                  ? 'Historical listing'
                                  : matchFeedGroup(job) == 0
                                  ? 'Preferred job'
                                  : matchFeedGroup(job) == 1
                                  ? 'Checked skill'
                                  : matchScore > 0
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
                                        right: compact ? cardSpacing : 12,
                                        bottom: compact ? 14 : 14,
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
                                              flex: 4,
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
                                                    cacheWidth:
                                                        (cardWidth *
                                                                MediaQuery.devicePixelRatioOf(
                                                                  context,
                                                                ))
                                                            .ceil(),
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
                                                      bottom: compact ? 6 : 12,
                                                      right: compact ? 6 : 12,
                                                      child: Container(
                                                        width: compact
                                                            ? 30
                                                            : logoAsset ==
                                                                  PesoEmployerBranding
                                                                      .puregoldLogoAsset
                                                            ? 88
                                                            : 50,
                                                        height: compact
                                                            ? 30
                                                            : 50,
                                                        padding: EdgeInsets.all(
                                                          compact ? 3 : 5,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                compact
                                                                    ? 8
                                                                    : 12,
                                                              ),
                                                        ),
                                                        child: PesoEmployerLogo(
                                                          company:
                                                              job['company']
                                                                  ?.toString() ??
                                                              job['title']
                                                                  ?.toString(),
                                                          logoUrl: logoUrl,
                                                          size: compact
                                                              ? 18
                                                              : 24,
                                                        ),
                                                      ),
                                                    ),
                                                  if (!compact &&
                                                      job['category'] != null)
                                                    Positioned(
                                                      bottom: medium ? 8 : 12,
                                                      left: medium ? 8 : 15,
                                                      child: Container(
                                                        constraints:
                                                            BoxConstraints(
                                                              maxWidth: medium
                                                                  ? 130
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
                                                              0xFF006D37,
                                                            ),
                                                            fontSize: medium
                                                                ? 10.5
                                                                : 11.5,
                                                            fontWeight:
                                                                FontWeight.w700,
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
                                                                horizontal: 5,
                                                                vertical: 3,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: const Color(
                                                              0xFF0F2A1E,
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
                                                                compact
                                                                    ? isHistorical
                                                                          ? 'Historical'
                                                                          : matchScore >
                                                                                0
                                                                          ? '$matchScore%'
                                                                          : 'New'
                                                                    : featuredStatus,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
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
                                                                      compact
                                                                      ? 8.5
                                                                      : medium
                                                                      ? 10.5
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
                                              flex: 5,
                                              child: _matchCardBody(
                                                context,
                                                job,
                                                matchScore,
                                                compact: compact,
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
                          ),
                        );
                      },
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

  /// Title, employer and match score for a featured card. Sizes stay
  /// readable on phones (no text below 11.5px).
  Widget _matchCardBody(
    BuildContext context,
    Map<String, dynamic> job,
    int matchScore, {
    required bool compact,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 8 : 14,
        compact ? 7 : 12,
        compact ? 8 : 14,
        compact ? 7 : 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            localizedNoticeTitle(
              job['title']?.toString() ?? '',
              selectedLanguage,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 11.5 : 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: context.pesoTextPrimary,
              height: compact ? 1.15 : 1.25,
            ),
          ),
          SizedBox(height: compact ? 3 : 4),
          Row(
            children: [
              Icon(
                Icons.business_rounded,
                size: compact ? 10 : 14,
                color: context.pesoTextMuted,
              ),
              SizedBox(width: compact ? 3 : 5),
              Expanded(
                child: Text(
                  job['company']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 9.5 : 13,
                    color: context.pesoTextSecondary,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Row(
            children: [
              Flexible(
                child: PesoStatusChip(
                  label: '$matchScore% match',
                  tone: matchScore >= 90 ? PesoTone.gold : PesoTone.success,
                  icon: Icons.auto_awesome_rounded,
                  dense: true,
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  'Details',
                  style: TextStyle(
                    color: context.pesoAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: context.pesoAccent,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroBanner(
    BuildContext context,
    bool compact,
    bool hasHistoricalListings,
  ) {
    final greeting = newRegistration
        ? selectedLanguage == 'Tagalog'
              ? 'Maligayang pagdating sa JobKonek, ${userName.split(" ")[0]}!'
              : selectedLanguage == 'Taglish'
              ? 'Welcome sa JobKonek, ${userName.split(" ")[0]}!'
              : 'Welcome to JobKonek, ${userName.split(" ")[0]}!'
        : translate('Welcome back, ${userName.split(" ")[0]}!');
    final description = hasHistoricalListings
        ? selectedLanguage == 'English'
              ? 'Historical PESO source listings; current availability is not confirmed.'
              : 'Mga dating PESO source listing; hindi kumpirmado kung bukas pa ngayon.'
        : selectedLanguage == 'English'
        ? 'Recommended PESO Montalban openings matched to your profile.'
        : 'Mga inirerekomendang trabaho sa PESO Montalban na tugma sa iyong profile.';
    return HoverGlow(
      borderRadius: BorderRadius.circular(16),
      glowColor: const Color(0xFF72D7A2),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 22,
          vertical: compact ? 14 : 18,
        ),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [PesoTokens.brandGreenDark, PesoTokens.brandGreen],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
          boxShadow: context.isPesoDark
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x1A00552A),
                    blurRadius: 16,
                    offset: Offset(0, 6),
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
                        photoUrl: profilePhotoUrl,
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
                      fontSize: compact ? 17 : 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: compact ? 13 : 14,
                      height: 1.4,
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
    // Details come from Admin → Job Postings → PESO Desk.
    return ValueListenableBuilder<PesoDeskInfo>(
      valueListenable: PesoDeskStore.current,
      builder: (context, desk, _) => _deskCard(context, desk),
    );
  }

  Widget _deskCard(BuildContext context, PesoDeskInfo desk) {
    final colors = Theme.of(context).colorScheme;
    final open = desk.isOpenAt(DateTime.now());
    return Container(
      key: const ValueKey('peso-desk-card'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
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
                  desk.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${desk.location} · ${desk.hoursLabel}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                if (desk.notice.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    desk.notice,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: open
                  ? colors.secondaryContainer
                  : colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 7,
                  color: open ? colors.primary : colors.outline,
                ),
                const SizedBox(width: 5),
                Text(
                  open ? 'Open' : 'Closed',
                  style: TextStyle(
                    color: open
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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
    final hasHistoricalListings = jobs.any(
      (job) => job['isHistoricalListing'] == true,
    );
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
            trailing: TextButton(
              onPressed:
                  onSeeAllVacancies ??
                  (loadingMoreJobs ? null : onLoadMoreJobs),
              child: Text(
                selectedLanguage == 'English' ? 'See all' : 'Tingnan lahat',
              ),
            ),
          ),
          Text(
            hasHistoricalListings
                ? 'Previously listed local roles; current availability is unconfirmed.'
                : selectedLanguage == 'English'
                ? 'Open local roles in Montalban'
                : 'Mga bukas na lokal na trabaho sa Montalban',
            style: TextStyle(color: context.pesoTextSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              if (MediaQuery.sizeOf(context).width < 520) {
                const spacing = 8.0;
                final cardWidth = (constraints.maxWidth - spacing * 3) / 3;
                return SizedBox(
                  height: 220,
                  child: FeaturedOpportunitiesCarousel(
                    itemCount: jobs.length,
                    previousTooltip: 'Previous job vacancies',
                    nextTooltip: 'Next job vacancies',
                    itemBuilder: (context, index) => SizedBox(
                      width: cardWidth + spacing,
                      child: Padding(
                        padding: const EdgeInsets.only(right: spacing),
                        child: _vacancyCard(
                          context,
                          jobs[index],
                          index: index,
                          row: false,
                        ),
                      ),
                    ),
                  ),
                );
              }

              const spacing = 14.0;
              final columns = constraints.maxWidth < 520
                  ? 3
                  : constraints.maxWidth < 820
                  ? 2
                  : 3;
              final cardWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (var index = 0; index < jobs.length; index++)
                    SizedBox(
                      width: cardWidth,
                      child: _vacancyCard(
                        context,
                        jobs[index],
                        index: index,
                        row: columns == 1,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _vacancyCard(
    BuildContext context,
    Map<String, dynamic> job, {
    required int index,
    required bool row,
  }) {
    return UserVacancyCard(
      job: job,
      index: index,
      row: row,
      onTap: () => _showJobDetails(context, job),
      cardKey: ValueKey<String>(
        'job-feed-vacancy-card-${job['id']?.toString() ?? job['title']?.toString() ?? index.toString()}',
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

  /// Opens the full job details pop-up (used by the Vacancies tab too).
  Future<void> showJobDetails(BuildContext context, Map<String, dynamic> job) {
    _latestJobFeed.value = this;
    return _showJobDetails(context, job);
  }

  Future<void> _showJobDetails(
    BuildContext context,
    Map<String, dynamic> job,
  ) async {
    final dialog = showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final compact =
            MediaQuery.sizeOf(dialogContext).width < pesoCompactBreakpoint;
        return ValueListenableBuilder<UserJobFeedTab?>(
          valueListenable: _latestJobFeed,
          builder: (context, latest, _) => _DeferredJobDetailsDialog(
            compact: compact,
            contentBuilder: (context) =>
                (latest ?? this)._buildJobDetailsDialog(context, job),
          ),
        );
      },
    );
    final needsSelectionForTranslation =
        selectedLanguage != 'English' && job['isHistoricalListing'] != true;
    if (needsSelectionForTranslation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) onSelectJob(job);
      });
    }
    await dialog;
  }

  Widget _buildJobDetailsDialog(
    BuildContext context,
    Map<String, dynamic> job,
  ) {
    final size = MediaQuery.sizeOf(context);
    final colors = Theme.of(context).colorScheme;
    final compact = size.width < pesoCompactBreakpoint;
    final isHistoricalListing = job['isHistoricalListing'] == true;
    final isCurrentJob = _isSameJob(selectedJob, job);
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
                    cacheWidth:
                        (dialogWidth * MediaQuery.devicePixelRatioOf(context))
                            .ceil(),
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
                                logoUrl: pesoJobLogoUrl(job),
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
                padding: EdgeInsets.all(compact ? 16 : 26),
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
                        fontSize: compact ? 17 : 20,
                        fontWeight: FontWeight.w900,
                        color: colors.onSurface,
                      ),
                    ),
                    SizedBox(height: compact ? 5 : 10),
                    Text(
                      displayedDescription,
                      style: TextStyle(
                        fontSize: compact ? 14 : 16,
                        color: colors.onSurfaceVariant,
                        height: compact ? 1.55 : 1.65,
                      ),
                    ),
                    if (selectedLanguage != 'English') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(
                            Icons.translate_rounded,
                            size: 18,
                            color: Color(0xFF006D37),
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
                      if (currentTranslation != null)
                        _buildOriginalEnglishPanel(
                          context,
                          title: title,
                          description: description,
                          requirements: requirements,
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
                            Text(
                              isHistoricalListing
                                  ? 'Historical PESO source listing — current availability not confirmed'
                                  : 'Public source listing — current availability not confirmed',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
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
                    if (isFacebookSourcedJob(job)) ...[
                      SizedBox(height: compact ? 10 : 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FacebookSourceBadge(job: job),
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
                        fontSize: compact ? 17 : 20,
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

  /// The employer's original English text stays available next to any
  /// translation, because the English listing is the authoritative version.
  Widget _buildOriginalEnglishPanel(
    BuildContext context, {
    required String title,
    required String description,
    required List<dynamic> requirements,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: context.pesoInputSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
          side: BorderSide(color: context.pesoBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey('job-details-original-english'),
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            leading: Icon(Icons.article_outlined, color: context.pesoAccent),
            title: Text(
              'Original English description & requirements',
              style: TextStyle(
                color: context.pesoTextPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  color: context.pesoTextSecondary,
                  fontSize: 14,
                  height: 1.55,
                ),
              ),
              if (requirements.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final requirement in requirements)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: context.pesoAccent,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '$requirement',
                            style: TextStyle(
                              color: context.pesoTextSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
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
                fontSize: compact ? 12.5 : 14,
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
                fontSize: compact ? 12.5 : 14,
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
    this.previousTooltip = 'Previous featured opportunities',
    this.nextTooltip = 'Next featured opportunities',
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int? gridColumns;
  final String previousTooltip;
  final String nextTooltip;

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrowState());
  }

  void _updateArrowState() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.62,
        ),
        itemBuilder: widget.itemBuilder,
      );
    }

    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
            return false;
          },
          child: ListView.builder(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            itemCount: widget.itemCount,
            itemBuilder: widget.itemBuilder,
          ),
        ),
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final hasScrollMetrics =
                  _controller.hasClients &&
                  _controller.position.hasContentDimensions;
              final canPrevious =
                  hasScrollMetrics &&
                  _controller.offset > _controller.position.minScrollExtent + 1;
              final canNext =
                  hasScrollMetrics &&
                  _controller.offset < _controller.position.maxScrollExtent - 1;
              return Stack(
                children: [
                  if (canPrevious)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton.filledTonal(
                        tooltip: widget.previousTooltip,
                        onPressed: () => _scroll(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                    ),
                  if (canNext)
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton.filledTonal(
                        tooltip: widget.nextTooltip,
                        onPressed: () => _scroll(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Whether a scored job belongs under "Match" in the Job Feed: it is the
/// applicant's preferred occupation, the work of a part VII skill they
/// ticked, or 50% and up. Older scores without the flag use the 50% rule.
bool jobIsInMatchFeed(Map<String, dynamic> job) {
  final score = job['qualificationScore'];
  if (score is! int) return false;
  final flag = job['inMatchFeed'];
  return flag is bool ? flag : score >= preVettedScore;
}

/// Order inside "Match": 0 preferred occupation, 1 ticked skill, 2 other.
int matchFeedGroup(Map<String, dynamic> job) {
  bool named(Object? value) => value is List && value.isNotEmpty;
  if (named(job['matchPreferredOccupations'])) return 0;
  if (named(job['matchCheckedSkills'])) return 1;
  return 2;
}
