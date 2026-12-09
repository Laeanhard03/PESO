import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Login_register_pages/auth_ui.dart';
import '../Reusable_Designs/responsive_layout.dart';
import '../Reusable_Designs/reusable_ui.dart';
import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_marquee.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../Reusable_Designs/peso_theme.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/site_consent_preferences.dart';
import '../../peso_logic/historical_job_openings.dart';
import 'peso_public_services.dart';
import 'jobkonek_tutorial.dart';
import '../Reusable_Designs/spotlight_tour.dart';
import 'site_entry_consent.dart';
import '../Reusable_Designs/theme_preferences.dart';

import 'package:qr/qr.dart';

/// Direct download of the Android app. GitHub serves whatever asset is named
/// `JobKonek.apk` on the newest published release, so this link keeps
/// working across future builds without editing this page again.
const String _pesoAppInstallLink =
    'https://github.com/athaliakrys-hub/peso-app/releases/latest/download/JobKonek.apk';

class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<SpotlightTourState> _spotlightKey =
      GlobalKey<SpotlightTourState>();
  final GlobalKey _tourCreateAccount = GlobalKey(
    debugLabel: 'landing-create-account',
  );
  final GlobalKey _tourExploreJobs = GlobalKey(
    debugLabel: 'landing-explore-jobs',
  );
  final GlobalKey _tourHowItWorks = GlobalKey(
    debugLabel: 'landing-how-it-works',
  );
  final TextEditingController _jobSearchController = TextEditingController();

  int _activePageIndex = 0;
  String _selectedJobFilter = 'All roles';
  String _selectedGalleryFilter = 'All photos';
  bool _isScrolled = false;
  List<_LandingJob> _landingJobs = const [];
  List<_LandingJob> _featuredJobs = const [];
  List<Map<String, dynamic>> _managedGallery = const [];
  bool _galleryConfigured = false;
  List<Map<String, dynamic>> _managedPartners = const [];
  bool _partnersConfigured = false;
  String? _publicNextPageToken;
  bool _publicLoadingMore = false;
  int _publicRequestGeneration = 0;
  Timer? _publicSearchDebounce;
  Timer? _publicSyncTimer;
  bool _publicJobsLoading = true;
  String? _publicJobsError;
  bool _showCookieBanner = false;
  bool _entryConsentFlowBusy = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _loadPublicJobs();
    unawaited(_loadPublicSiteContent());
    _publicSyncTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!mounted || _publicJobsLoading || _publicLoadingMore) return;
      unawaited(_loadPublicJobs());
      unawaited(_refreshFeaturedJobs());
      unawaited(_loadPublicSiteContent());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_runEntryConsentFlow());
    });
  }

  Future<void> _runEntryConsentFlow() async {
    if (!kIsWeb || _entryConsentFlowBusy) return;
    _entryConsentFlowBusy = true;
    try {
      final hasAcknowledgedNotice =
          await SiteConsentPreferences.hasAcknowledgedNotice();
      if (!mounted) return;
      if (!hasAcknowledgedNotice) {
        final decision = await SiteEntryNoticeDialog.show(context);
        if (!mounted || decision == null) return;
        await SiteConsentPreferences.acknowledgeNotice(
          remember: decision.remember,
        );
      }
      if (!mounted) return;
      final cookieChoice = await SiteConsentPreferences.readCookieChoice();
      if (!mounted) return;
      if (cookieChoice == null) {
        setState(() => _showCookieBanner = true);
        return;
      }
      await _askThemeThenStartSpotlight();
    } finally {
      _entryConsentFlowBusy = false;
    }
  }

  /// Ask for the theme on each page load, then start the guided tour.
  Future<void> _askThemeThenStartSpotlight() async {
    await ThemeChoicePrompt.showOnPageLoad(context);
    if (mounted) _startSpotlightAfterConsent();
  }

  // The guide runs once per page load (after Terms and the theme choice),
  // even if it was finished or skipped on an earlier visit.
  static bool _guideShownThisPageLoad = false;

  void _startSpotlightAfterConsent() {
    if (_guideShownThisPageLoad) return;
    _guideShownThisPageLoad = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_spotlightKey.currentState?.start(replay: true));
      }
    });
  }

  Future<void> _saveCookieChoice(String choice) async {
    await SiteConsentPreferences.saveCookieChoice(choice);
    if (!mounted) return;
    setState(() => _showCookieBanner = false);
    await _askThemeThenStartSpotlight();
  }

  Future<void> _showPrivacyDetailsFromCookieBanner() async {
    final remember = await SiteConsentPreferences.isNoticeRemembered();
    if (!mounted) return;
    final decision = await SiteEntryNoticeDialog.show(
      context,
      initialRemember: remember,
    );
    if (!mounted || decision == null) return;
    await SiteConsentPreferences.acknowledgeNotice(remember: decision.remember);
  }

  Future<void> _openPrivacyCookieSettings() async {
    _spotlightKey.currentState?.dismiss();
    final remember = await SiteConsentPreferences.isNoticeRemembered();
    if (!mounted) return;
    final decision = await SiteEntryNoticeDialog.show(
      context,
      initialRemember: remember,
    );
    if (!mounted || decision == null) return;
    await SiteConsentPreferences.acknowledgeNotice(remember: decision.remember);
    if (mounted) setState(() => _showCookieBanner = true);
  }

  String? get _publicCategory => switch (_selectedJobFilter) {
    'Walk-in Application' => 'walk_in_application',
    'Local Recruitment Activity' => 'local_recruitment_activity',
    'SEAP Program' => 'seap',
    'Government Internship Program (GIP)' => 'gip',
    _ => null,
  };
  String? get _publicEmploymentType =>
      _selectedJobFilter == 'All roles' || _publicCategory != null
      ? null
      : _selectedJobFilter;

  void _schedulePublicJobSearch() {
    _publicSearchDebounce?.cancel();
    _publicSearchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_loadPublicJobs()),
    );
  }

  Future<void> _refreshFeaturedJobs() async {
    try {
      final response = await PesoApiClient.publicListJobs(limit: 6);
      final page = response['jobs'];
      if (!mounted || page is! List) return;
      final records = page
          .whereType<Map>()
          .map((job) => Map<String, dynamic>.from(job))
          .toList(growable: false);
      final displayRecords = await jobListingsForDisplay(
        publishedJobs: records,
        allowHistoricalFallback: kDebugMode,
      );
      if (!mounted) return;
      setState(
        () => _featuredJobs = displayRecords
            .map(_LandingJob.fromApi)
            .toList(growable: false),
      );
    } catch (_) {
      // Keep the last verified saved opportunities if temporarily offline.
    }
  }

  Future<void> _loadPublicSiteContent() async {
    try {
      final response = await PesoApiClient.publicGetLandingSiteContent();
      final rawGallery = response['gallery'];
      final rawPartners = response['partners'];
      final gallery = rawGallery is List
          ? rawGallery
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .where((item) {
                  final url = Uri.tryParse(item['imageUrl']?.toString() ?? '');
                  return (item['title']?.toString().trim().isNotEmpty ??
                          false) &&
                      url != null &&
                      (url.scheme == 'https' && url.host.isNotEmpty ||
                          (item['imageUrl']?.toString().startsWith(
                                'asset:lib/assets/peso_gallery',
                              ) ??
                              false));
                })
                .toList()
          : <Map<String, dynamic>>[];
      final partners = rawPartners is List
          ? rawPartners
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .where((item) {
                  final url = Uri.tryParse(item['logoUrl']?.toString() ?? '');
                  final assetPath = item['logoUrl']?.toString() ?? '';
                  return (item['name']?.toString().trim().isNotEmpty ??
                          false) &&
                      (PesoImageAssets.partnerLogos.any(
                            (partner) => 'asset:${partner.asset}' == assetPath,
                          ) ||
                          (url != null &&
                              url.scheme == 'https' &&
                              url.host.isNotEmpty));
                })
                .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _managedGallery = gallery;
        _galleryConfigured =
            response['galleryConfigured'] == true || gallery.isNotEmpty;
        _managedPartners = partners;
        _partnersConfigured =
            response['partnersConfigured'] == true || partners.isNotEmpty;
      });
    } catch (_) {
      // Keep the bundled PESO photo archive and partner logos if the API has
      // not been configured or custom public content is temporarily offline.
    }
  }

  Future<void> _loadPublicJobs() async {
    final generation = ++_publicRequestGeneration;
    final search = _jobSearchController.text.trim();
    if (mounted) {
      setState(() {
        _publicJobsLoading = true;
        _publicJobsError = null;
      });
    }
    try {
      final result = await PesoApiClient.publicListJobs(
        limit: 60,
        search: search,
        category: _publicCategory,
        employmentType: _publicEmploymentType,
      );
      final page = result['jobs'];
      if (page is! List) {
        throw const FormatException('Invalid PESO job response');
      }
      final records = page
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      final allowHistoricalFallback =
          kDebugMode &&
          search.isEmpty &&
          _selectedJobFilter == 'All roles' &&
          _publicCategory == null &&
          _publicEmploymentType == null;
      final displayRecords = (await jobListingsForDisplay(
        publishedJobs: records,
        allowHistoricalFallback: allowHistoricalFallback,
      )).map(_LandingJob.fromApi).toList(growable: false);
      if (!mounted || generation != _publicRequestGeneration) return;
      setState(() {
        _landingJobs = displayRecords;
        _publicNextPageToken = result['nextPageToken']?.toString();
        _publicJobsLoading = false;
        _publicJobsError = null;
        if (search.isEmpty && _selectedJobFilter == 'All roles') {
          _featuredJobs = displayRecords.take(6).toList();
        }
      });
    } catch (_) {
      if (!mounted || generation != _publicRequestGeneration) return;
      setState(() {
        _publicJobsLoading = false;
        _publicJobsError = 'Could not load published PESO jobs. Please retry.';
      });
    }
  }

  Future<void> _loadMorePublicJobs() async {
    final token = _publicNextPageToken;
    if (_publicJobsLoading || _publicLoadingMore || token == null) return;
    final generation = _publicRequestGeneration;
    setState(() => _publicLoadingMore = true);
    try {
      final result = await PesoApiClient.publicListJobs(
        limit: 60,
        pageToken: token,
        search: _jobSearchController.text.trim(),
        category: _publicCategory,
        employmentType: _publicEmploymentType,
      );
      final page = result['jobs'];
      if (page is! List) {
        throw const FormatException('Invalid PESO job response');
      }
      if (!mounted || generation != _publicRequestGeneration) return;
      final known = _landingJobs.map((job) => job.id).toSet();
      final additions = page
          .whereType<Map>()
          .map((item) => _LandingJob.fromApi(Map<String, dynamic>.from(item)))
          .where((job) => known.add(job.id))
          .toList();
      setState(() {
        _landingJobs.addAll(additions);
        _publicNextPageToken = result['nextPageToken']?.toString();
      });
    } catch (_) {
      if (mounted) {
        setState(() => _publicJobsError = 'Could not load more jobs. Retry.');
      }
    } finally {
      if (mounted) setState(() => _publicLoadingMore = false);
    }
  }

  void _handleScroll() {
    final isScrolled = _scrollController.offset > 24;
    if (isScrolled != _isScrolled && mounted) {
      setState(() => _isScrolled = isScrolled);
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }
  }

  void _openJobSearch() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _activePageIndex = 1);
    _scrollToTop();
  }

  @override
  void dispose() {
    _publicSearchDebounce?.cancel();
    _publicSyncTimer?.cancel();
    _scrollController.dispose();
    _jobSearchController.dispose();
    super.dispose();
  }

  void _startSpotlightTour() {
    if (_activePageIndex != 0) {
      setState(() => _activePageIndex = 0);
      _scrollToTop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_spotlightKey.currentState?.start(replay: true));
      });
      return;
    }
    unawaited(_spotlightKey.currentState?.start(replay: true));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < PesoTokens.breakpointCompact;

    return SpotlightTour(
      key: _spotlightKey,
      autoStart: false,
      tourId: 'landing-spotlight-v2',
      steps: [
        SpotlightStep(
          target: _tourCreateAccount,
          title: 'Create your PESO account',
          description: 'This real button opens registration. Tap it to begin, or choose Next to preview the other tools.',
        ),
        SpotlightStep(
          target: _tourExploreJobs,
          title: 'Explore active vacancies',
          description: 'This opens the live job board. Search by employer or role and review each listing carefully.',
        ),
        SpotlightStep(
          target: _tourHowItWorks,
          title: 'Review the complete walkthrough',
          description: 'This interactive guide explains registration, NSRP, job matching and tracking applications.',
          actionHint: 'Scroll here again anytime, or finish this tour.',
        ),
      ],
      child: Scaffold(
        key: _scaffoldKey,
        extendBodyBehindAppBar: false,
        backgroundColor: context.pesoPageSurface,
        floatingActionButton: _showCookieBanner
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: _isScrolled
                        ? FloatingActionButton.small(
                            key: const Key('landing-scroll-to-top'),
                            heroTag: 'landing-scroll-to-top',
                            tooltip: 'Back to top',
                            backgroundColor: PesoTokens.brandGreenDark,
                            foregroundColor: Colors.white,
                            onPressed: _scrollToTop,
                            child: const Icon(Icons.arrow_upward_rounded),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey<String>(
                              'landing-scroll-to-top-hidden',
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  FloatingActionButton.extended(
                    key: const Key('landing-start-spotlight'),
                    heroTag: 'landing-spotlight-help',
                    tooltip: 'Replay the guided page tour',
                    backgroundColor: PesoTokens.brandGreenDark,
                    foregroundColor: Colors.white,
                    onPressed: _startSpotlightTour,
                    icon: const Icon(Icons.tips_and_updates_outlined),
                    label: const Text('Guide me'),
                  ),
                ],
              ),
        appBar: AdaptiveNavBar(
          activeIndex: _activePageIndex,
          isScrolled: _isScrolled,
          onTabSelected: (index) {
            setState(() => _activePageIndex = index);
            _scrollToTop();
          },
          onRegisterTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AuthPage(initialIsLogin: false),
            ),
          ),
          onLoginTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AuthPage(initialIsLogin: true),
            ),
          ),
          showAuthActions: true,
        ),
        bottomNavigationBar: _showCookieBanner
            ? CookieConsentBanner(
                onAcceptAll: () => unawaited(_saveCookieChoice('all-v1')),
                onEssentialOnly: () =>
                    unawaited(_saveCookieChoice('essential-v1')),
                onViewPrivacy: () =>
                    unawaited(_showPrivacyDetailsFromCookieBanner()),
              )
            : isMobile
            ? MobileBottomNavBar(
                activeIndex: _activePageIndex,
                onTabSelected: (index) {
                  setState(() => _activePageIndex = index);
                  _scrollToTop();
                },
              )
            : null,
        body: SingleChildScrollView(
          controller: _scrollController,
          child: Column(
            children: [
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  final slide = Tween<Offset>(
                    begin: const Offset(0, 0.025),
                    end: Offset.zero,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: slide, child: child),
                  );
                },
                child: Container(
                  key: ValueKey<int>(_activePageIndex),
                  child: _buildActiveContent(),
                ),
              ),
              GlobalFooter(
                pesoGreen: PesoTokens.brandGreen,
                onTabSelected: (index) {
                  setState(() => _activePageIndex = index);
                  _scrollToTop();
                },
                onServiceRequested: (code) =>
                    PesoPublicServices.showDetails(context, code),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Center(
                  child: TextButton.icon(
                    key: const Key('privacy-cookie-settings'),
                    onPressed: () => unawaited(_openPrivacyCookieSettings()),
                    icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                    label: const Text('Privacy & cookie settings'),
                  ),
                ),
              ),
              // Clearance so the floating "Guide me" button never covers the
              // last footer links at the end of the page.
              if (!_showCookieBanner)
                const SizedBox(
                  key: ValueKey<String>('landing-fab-clearance'),
                  height: 72,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveContent() {
    switch (_activePageIndex) {
      case 0:
        return _buildHomeContent();
      case 1:
        return _buildDedicatedJobsPage();
      case 2:
        return _buildGalleryPage();
      case 3:
        return _buildHistoryPage();
      case 4:
        return _buildDedicatedAboutPage();
      default:
        return _buildHomeContent();
    }
  }

  /// Opens the registration form as a popup over the landing page. The X
  /// button (or tapping outside) dismisses it and returns to the page.
  Future<void> _showRegistrationPopup() async {
    final media = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dialogContext) {
        return Dialog(
          key: const Key('landing-registration-popup'),
          insetPadding: const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PesoTokens.radiusXL),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 600,
              maxHeight: media.height * 0.9,
            ),
            child: AuthPage(
              initialIsLogin: false,
              embedded: true,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        );
      },
    );
  }

  // ==========================================
  // TAB 0: HOME PAGE
  // ==========================================
  Widget _buildHomeContent() {
    return Column(
      children: [
        ScrollReveal(
          scrollController: _scrollController,
          child: HeroSection(
            exploreJobsKey: _tourExploreJobs,
            createAccountKey: _tourCreateAccount,
            onPrimaryTap: () {
              if (_spotlightKey.currentState?.isShowing ?? false) {
                _spotlightKey.currentState?.finish();
              }
              setState(() => _activePageIndex = 1);
              _scrollToTop();
            },
            onSecondaryTap: () {
              if (_spotlightKey.currentState?.isShowing ?? false) {
                _spotlightKey.currentState?.finish();
              }
              _showRegistrationPopup();
            },
          ),
        ),
        const SizedBox(
          key: ValueKey<String>('home-hero-ticker-gap'),
          height: PesoTokens.spacingLG,
        ),
        _buildHomeTicker(),
        ScrollReveal(
          scrollController: _scrollController,
          child: _buildHowItWorks(),
        ),
        _homeSectionBridge(context.pesoSurface, context.pesoPageSurface),
        ScrollReveal(
          scrollController: _scrollController,
          beginOffset: const Offset(-0.035, 0),
          child: _buildSearchAndFilters(isDedicated: false),
        ),
        ScrollReveal(
          scrollController: _scrollController,
          beginOffset: const Offset(0.035, 0),
          child: _buildRecommendedJobs(),
        ),
        ScrollReveal(
          key: const ValueKey<String>('home-partners-scroll-reveal'),
          scrollController: _scrollController,
          beginOffset: const Offset(-0.035, 0),
          child: _buildPartnersStrip(),
        ),
        _homeSectionBridge(context.pesoPageSurface, PesoTokens.brandGreen),
        ScrollReveal(
          key: const ValueKey<String>('home-programs-scroll-reveal'),
          scrollController: _scrollController,
          child: PesoPublicServices(scrollController: _scrollController),
        ),
        ScrollReveal(
          key: const ValueKey<String>('home-faq-scroll-reveal'),
          scrollController: _scrollController,
          beginOffset: const Offset(-0.035, 0),
          child: _buildFaq(),
        ),
        _buildDownloadApp(),
      ],
    );
  }

  // A shared, subtle color bridge makes the home page read as a continuous
  // journey rather than unrelated full-bleed sections.
  Widget _homeSectionBridge(Color from, Color to) {
    final compact =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return Container(
      width: double.infinity,
      height: compact ? 28 : 48,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [from, to],
        ),
      ),
    );
  }

  Widget _buildHomeTicker() {
    const items = <String>[
      'PESO JOBKONEK',
      'TRABAHO SA PESO',
      'MONTALBAN, RIZAL',
      'VERIFIED LOCAL JOBS',
      'NSRP FORM 1 READY',
    ];
    return Container(
      key: const ValueKey<String>('home-ticker'),
      width: double.infinity,
      decoration: const BoxDecoration(
        color: PesoTokens.brandGreen,
        border: Border.symmetric(
          horizontal: BorderSide(color: PesoTokens.brandGreenDark),
        ),
      ),
      child: PesoMarquee(
        height: 44,
        gap: 24,
        speed: 36,
        semanticLabel: 'PESO JobKonek highlights',
        children: [
          for (var index = 0; index < items.length; index++) ...[
            Text(
              items[index],
              style: PesoTokens.labelLarge.copyWith(
                color: index.isEven ? Colors.white : PesoTokens.accentGold,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
              ),
            ),
            const Icon(Icons.circle, size: 5, color: Color(0xFFD6A441)),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // TAB 1: DEDICATED JOBS PAGE
  // ==========================================
  Widget _buildDedicatedJobsPage() {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < PesoTokens.breakpointCompact;
    final searchQuery = _jobSearchController.text.trim().toLowerCase();
    final visibleJobs = _landingJobs.where((job) {
      final matchesSearch =
          searchQuery.isEmpty ||
          <String>[
            job.title,
            job.company,
            job.location,
            job.type,
            ...job.tags,
          ].any((value) => value.toLowerCase().contains(searchQuery));
      final matchesFilter =
          _selectedJobFilter == 'All roles' ||
          job.categoryLabel == _selectedJobFilter ||
          job.type == _selectedJobFilter;
      return matchesSearch && matchesFilter;
    }).toList();

    return Container(
      color: context.pesoPageSurface,
      padding: EdgeInsets.fromLTRB(
        isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing3XL,
        isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        PesoTokens.spacing3XL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScrollReveal(
                  scrollController: _scrollController,
                  beginOffset: const Offset(-0.035, 0),
                  child: _buildJobsIntro(isMobile),
                ),
                const SizedBox(height: PesoTokens.spacingLG),
                ScrollReveal(
                  scrollController: _scrollController,
                  delay: const Duration(milliseconds: 100),
                  beginOffset: const Offset(0.035, 0),
                  child: _buildJobsSearchAndFilters(isMobile),
                ),
                const SizedBox(height: PesoTokens.spacing3XL),
                ScrollReveal(
                  scrollController: _scrollController,
                  delay: const Duration(milliseconds: 180),
                  child: _buildJobsResults(visibleJobs, isMobile),
                ),
                if (_publicNextPageToken != null && !_publicJobsLoading)
                  Center(
                    child: FilledButton.tonalIcon(
                      onPressed: _publicLoadingMore
                          ? null
                          : _loadMorePublicJobs,
                      icon: _publicLoadingMore
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more_rounded),
                      label: Text(
                        _publicLoadingMore
                            ? 'Loading jobs...'
                            : 'Load more saved jobs',
                      ),
                    ),
                  ),
                const SizedBox(height: PesoTokens.spacing3XL),
                ScrollReveal(
                  scrollController: _scrollController,
                  delay: const Duration(milliseconds: 260),
                  child: _buildJobsCallToAction(isMobile),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsIntro(bool isMobile) {
    return Container(
      padding: EdgeInsets.all(
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing3XL,
      ),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: PesoTokens.spacingMD,
              vertical: PesoTokens.spacingSM,
            ),
            decoration: BoxDecoration(
              color: context.pesoSoftGreen,
              borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
            ),
            child: Text(
              'PESO MONTALBAN JOB BOARD',
              style: PesoTokens.labelSmall.copyWith(
                color: context.pesoAccent,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          Text(
            'Find work that moves you forward.',
            style: PesoTokens.displaySmall.copyWith(
              color: context.pesoTextPrimary,
              fontSize: isMobile ? 32 : 42,
              height: 1.12,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Explore local opportunities, compare the details, and sign in to check your fit and apply.',
            style: PesoTokens.bodyLarge.copyWith(
              color: context.pesoTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsSearchAndFilters(bool isMobile) {
    final filters = <String>[
      'All roles',
      'Walk-in Application',
      'Local Recruitment Activity',
      'SEAP Program',
      'Government Internship Program (GIP)',
      ..._landingJobs
          .map((job) => job.type)
          .where((type) => type.isNotEmpty)
          .toSet(),
      if (!{
            'All roles',
            'Walk-in Application',
            'Local Recruitment Activity',
            'SEAP Program',
            'Government Internship Program (GIP)',
          }.contains(_selectedJobFilter) &&
          !_landingJobs.any((job) => job.type == _selectedJobFilter))
        _selectedJobFilter,
    ];

    return Container(
      padding: EdgeInsets.all(
        isMobile ? PesoTokens.spacingMD : PesoTokens.spacingLG,
      ),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: context.pesoBorder),
        boxShadow: PesoTokens.shadowSM,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _jobSearchController,
            onChanged: (_) {
              setState(() {});
              _schedulePublicJobSearch();
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search by role, organization, or location',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _jobSearchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _jobSearchController.clear();
                        setState(() {});
                        unawaited(_loadPublicJobs());
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: context.pesoInputSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(PesoTokens.radiusInput),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: PesoTokens.spacingMD,
                vertical: PesoTokens.spacingMD,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          Wrap(
            spacing: PesoTokens.spacingSM,
            runSpacing: PesoTokens.spacingSM,
            children: filters.map((filter) {
              final selected = _selectedJobFilter == filter;
              return ChoiceChip(
                label: Text(filter),
                selected: selected,
                onSelected: (_) {
                  setState(() => _selectedJobFilter = filter);
                  unawaited(_loadPublicJobs());
                },
                selectedColor: context.pesoSoftGreen,
                backgroundColor: context.pesoRaisedSurface,
                side: BorderSide(
                  color: selected
                      ? PesoTokens.brandGreen.withValues(alpha: 0.45)
                      : context.pesoBorder,
                ),
                labelStyle: PesoTokens.labelMedium.copyWith(
                  color: selected
                      ? context.pesoAccent
                      : context.pesoTextSecondary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
                showCheckmark: false,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsResults(List<_LandingJob> jobs, bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Open opportunities',
                    style: PesoTokens.headlineLarge.copyWith(
                      color: context.pesoTextPrimary,
                      fontSize: isMobile ? 25 : 32,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.spacingXS),
                  Text(
                    '${jobs.length} ${jobs.length == 1 ? 'role' : 'roles'} shown',
                    style: PesoTokens.bodyMedium.copyWith(
                      color: context.pesoTextMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.tune_rounded,
              color: PesoTokens.brandGreen,
              size: 24,
            ),
          ],
        ),
        const SizedBox(height: PesoTokens.spacingLG),
        if (_publicJobsLoading)
          const Center(child: CircularProgressIndicator())
        else if (_publicJobsError != null)
          TextButton.icon(
            onPressed: _loadPublicJobs,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_publicJobsError!),
          )
        else if (jobs.isEmpty)
          _buildJobsEmptyState()
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1000
                  ? 3
                  : constraints.maxWidth >= 650
                  ? 2
                  : 1;
              final rowCount = (jobs.length + columns - 1) ~/ columns;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: List.generate(rowCount, (rowIndex) {
                  final rowStart = rowIndex * columns;
                  final rowJobs = jobs.skip(rowStart).take(columns).toList();
                  return Padding(
                    padding: EdgeInsets.only(
                      top: rowIndex == 0 ? 0 : PesoTokens.spacingLG,
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var column = 0; column < columns; column++) ...[
                            if (column > 0)
                              const SizedBox(width: PesoTokens.spacingLG),
                            Expanded(
                              child: column < rowJobs.length
                                  ? ScrollReveal(
                                      key: ValueKey<String>(
                                        'landing-job-${rowJobs[column].id}',
                                      ),
                                      scrollController: _scrollController,
                                      delay: Duration(
                                        milliseconds: column * 90,
                                      ),
                                      beginOffset: Offset(
                                        column.isEven ? -0.035 : 0.035,
                                        0,
                                      ),
                                      zoom: true,
                                      child: _LandingJobCard(
                                        job: rowJobs[column],
                                        onApply: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => const AuthPage(
                                              initialIsLogin: true,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              );
            },
          ),
      ],
    );
  }

  Widget _buildJobsEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PesoTokens.spacing3XL),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 38,
            color: context.pesoTextMuted,
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          Text(
            'No roles match your search',
            style: PesoTokens.headlineSmall.copyWith(
              color: context.pesoTextPrimary,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Try another keyword or choose a different role type.',
            textAlign: TextAlign.center,
            style: PesoTokens.bodyMedium.copyWith(color: context.pesoTextMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsCallToAction(bool isMobile) {
    return Container(
      padding: EdgeInsets.all(
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing2XL,
      ),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: context.pesoBorder),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _jobsCallToActionCopy(),
                const SizedBox(height: PesoTokens.spacingLG),
                _jobsSignInButton(),
                const SizedBox(height: PesoTokens.spacingSM),
                _jobsRegisterButton(),
              ],
            )
          : Row(
              children: [
                Expanded(child: _jobsCallToActionCopy()),
                const SizedBox(width: PesoTokens.spacingLG),
                _jobsSignInButton(),
                const SizedBox(width: PesoTokens.spacingSM),
                _jobsRegisterButton(),
              ],
            ),
    );
  }

  Widget _jobsCallToActionCopy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ready for your next step?',
          style: PesoTokens.headlineSmall.copyWith(
            color: context.pesoTextPrimary,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingXS),
        Text(
          'Sign in to review your qualifications and continue with an application.',
          style: PesoTokens.bodySmall.copyWith(color: context.pesoTextMuted),
        ),
      ],
    );
  }

  Widget _jobsSignInButton() {
    return OutlinedButton(
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AuthPage(initialIsLogin: true)),
      ),
      child: const Text('Sign in'),
    );
  }

  Widget _jobsRegisterButton() {
    return FilledButton(
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const AuthPage(initialIsLogin: false),
        ),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: PesoTokens.brandGreen,
        foregroundColor: Colors.white,
      ),
      child: const Text('Create account'),
    );
  }

  // ==========================================
  // TAB 2: GALLERY PAGE
  // ==========================================
  static final List<_PesoGalleryItem> _targetGalleryItems = <_PesoGalleryItem>[
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_local_recruitment_one.jpg',
      tag: 'LOCAL RECRUITMENT',
      category: 'Local Recruitment',
      title: 'Local recruitment activity - PESO Montalban (1)',
      description: 'Applicants completing NSRP registration and initial screening with Robinsons & Shopwise HR.',
    ),
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_local_recruitment_two.jpg',
      tag: 'LOCAL RECRUITMENT',
      category: 'Local Recruitment',
      title: 'Local recruitment activity - Waiting Area',
      description: 'Organized applicant queue inside PESO Montalban office at Rodriguez Municipal Hall.',
    ),
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_local_recruitment_tre.jpg',
      tag: 'PESO STAFF',
      category: 'Local Recruitment',
      title: 'Local recruitment activity - PESO Staff',
      description: 'PESO Montalban personnel assisting walk-in jobseekers and coordinating employer interviews.',
    ),
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_mega_jobfair_m1.jpg',
      tag: 'MEGA JOB FAIR',
      category: 'Mega Job Fair',
      title: 'Mega Job Fair - PESO Assistance Desk',
      description: '"Umuwing May Trabaho" - on-the-spot hiring celebration at Montalban Municipal Gymnasium.',
    ),
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_mega_jobfair_m2.jpg',
      tag: 'MEGA JOB FAIR',
      category: 'Mega Job Fair',
      title: 'Mega Job Fair - Applicant Registration',
      description: '"Tired But Hired" - verified Rodriguez residents matched with local and NCR employers.',
    ),
    const _PesoGalleryItem(
      asset: 'lib/assets/peso_gallery/peso_mega_jobfair_m3.jpg',
      tag: 'MEGA JOB FAIR',
      category: 'Mega Job Fair',
      title: 'Mega Job Fair - Employer Booths',
      description: '"Just Got Hired!" - hundreds of applicants interviewed across partner establishment booths.',
    ),
  ];

  Widget _buildGalleryPage() {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < PesoTokens.breakpointCompact;
    final useManagedGallery = _galleryConfigured || _managedGallery.isNotEmpty;
    final imageCount = useManagedGallery
        ? _managedGallery.length
        : _targetGalleryItems.length;
    final visibleIndexes = List<int>.generate(imageCount, (index) => index).where((
      index,
    ) {
      if (_selectedGalleryFilter == 'All photos') return true;
      if (useManagedGallery) {
        final item = _managedGallery[index];
        final description =
            '${item['category'] ?? ''} ${item['title'] ?? ''} ${item['caption'] ?? ''}'
                .toLowerCase();
        return _selectedGalleryFilter == 'Mega Job Fair'
            ? description.contains('mega') || description.contains('job fair')
            : description.contains('recruit');
      }
      return _targetGalleryItems[index].category == _selectedGalleryFilter;
    }).toList();

    final filters = Wrap(
      spacing: PesoTokens.spacingSM,
      runSpacing: PesoTokens.spacingSM,
      children: [
        for (final filter in const [
          'All photos',
          'Local Recruitment',
          'Mega Job Fair',
        ])
          ChoiceChip(
            label: Text(filter),
            selected: _selectedGalleryFilter == filter,
            onSelected: (_) => setState(() => _selectedGalleryFilter = filter),
            showCheckmark: false,
            backgroundColor: context.pesoRaisedSurface,
            selectedColor: context.pesoAccent,
            labelStyle: PesoTokens.labelSmall.copyWith(
              color: _selectedGalleryFilter == filter
                  ? Colors.white
                  : context.pesoTextMuted,
              fontWeight: FontWeight.w700,
            ),
            side: BorderSide(
              color: _selectedGalleryFilter == filter
                  ? context.pesoAccent
                  : context.pesoBorder,
            ),
            shape: const StadiumBorder(),
          ),
      ],
    );

    final headerCopy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'COMMUNITY & RECRUITMENT',
          style: PesoTokens.labelSmall.copyWith(
            color: PesoTokens.brandGreen,
            letterSpacing: 0.8,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'PESO Montalban in Action',
          style: PesoTokens.displayMedium.copyWith(
            color: context.pesoTextPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.2,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Recruitment activities and job fairs shown in the PESO Montalban project reference.',
          style: PesoTokens.bodyMedium.copyWith(color: context.pesoTextMuted),
        ),
      ],
    );

    final header = width >= 900
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: headerCopy),
              const SizedBox(width: PesoTokens.spacingLG),
              filters,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              headerCopy,
              const SizedBox(height: PesoTokens.spacingMD),
              filters,
            ],
          );

    return Container(
      color: context.pesoPageSurface,
      padding: EdgeInsets.only(
        top: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing3XL,
        bottom: PesoTokens.spacing3XL,
        left: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        right: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScrollReveal(
            scrollController: _scrollController,
            beginOffset: const Offset(-0.035, 0),
            child: header,
          ),
          const SizedBox(height: PesoTokens.spacing2XL),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1180
                  ? 3
                  : constraints.maxWidth >= 620
                  ? 2
                  : 1;
              final cardWidth =
                  (constraints.maxWidth -
                      (PesoTokens.spacingMD * (columns - 1))) /
                  columns;
              return AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: visibleIndexes.isEmpty
                    ? Padding(
                        key: ValueKey<String>(_selectedGalleryFilter),
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: const Center(
                          child: Text('No photos in this collection yet.'),
                        ),
                      )
                    : Wrap(
                        key: ValueKey<String>(_selectedGalleryFilter),
                        spacing: PesoTokens.spacingMD,
                        runSpacing: PesoTokens.spacingMD,
                        children: [
                          for (
                            var position = 0;
                            position < visibleIndexes.length;
                            position++
                          )
                            ScrollReveal(
                              key: ValueKey<String>(
                                'gallery-reveal-${visibleIndexes[position]}',
                              ),
                              scrollController: _scrollController,
                              delay: Duration(
                                milliseconds: (position % columns) * 90,
                              ),
                              beginOffset: Offset(
                                position.isEven ? -0.035 : 0.035,
                                0,
                              ),
                              zoom: true,
                              child: useManagedGallery
                                  ? _buildManagedGalleryImageCard(
                                      _managedGallery[visibleIndexes[position]],
                                      cardWidth,
                                    )
                                  : _buildTargetGalleryCard(
                                      _targetGalleryItems[visibleIndexes[position]],
                                      cardWidth,
                                    ),
                            ),
                        ],
                      ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTargetGalleryCard(_PesoGalleryItem item, double width) {
    return HoverGlow(
      glowColor: context.pesoAccent,
      borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
      child: Semantics(
        label: '${item.title}. ${item.description}',
        button: true,
        child: SizedBox(
          width: width,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _showGalleryPhoto(item),
              borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: context.pesoSurface,
                  borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
                  border: Border.all(color: context.pesoBorder),
                  boxShadow: PesoTokens.shadowSM,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.asset(
                            item.asset,
                            fit: BoxFit.cover,
                            cacheWidth: width > 700 ? 850 : 760,
                            errorBuilder: (_, _, _) => Container(
                              color: context.pesoSoftGreen,
                              child: const Center(
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: PesoTokens.brandGreen,
                                borderRadius: BorderRadius.circular(
                                  PesoTokens.radiusFull,
                                ),
                              ),
                              child: Text(
                                item.tag,
                                style: PesoTokens.labelSmall.copyWith(
                                  color: context.pesoSurface,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(PesoTokens.spacingMD),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PesoTokens.headlineSmall.copyWith(
                              color: context.pesoTextPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: PesoTokens.bodySmall.copyWith(
                              color: context.pesoTextMuted,
                              height: 1.4,
                            ),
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
      ),
    );
  }

  Future<void> _showGalleryPhoto(_PesoGalleryItem item) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.all(PesoTokens.spacingMD),
          backgroundColor: dialogContext.pesoSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.asset(
                      item.asset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: context.pesoSoftGreen,
                        child: const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(PesoTokens.spacingLG),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.tag,
                          style: PesoTokens.labelSmall.copyWith(
                            color: PesoTokens.brandGreen,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          style: PesoTokens.headlineSmall.copyWith(
                            color: dialogContext.pesoTextPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.description,
                          style: PesoTokens.bodyMedium.copyWith(
                            color: dialogContext.pesoTextMuted,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: PesoTokens.spacingMD),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            child: const Text('Close'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildManagedGalleryImageCard(
    Map<String, dynamic> item,
    double width,
  ) {
    final title = item['title']?.toString().trim() ?? 'PESO activity';
    final caption = item['caption']?.toString().trim() ?? '';
    final url = item['imageUrl']?.toString() ?? '';
    return HoverGlow(
      glowColor: context.pesoAccent,
      borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
      child: Semantics(
        label: caption.isEmpty ? title : '$title. $caption',
        image: true,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: url.startsWith('asset:')
                      ? Image.asset(
                          url.substring(6),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        )
                      : Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: context.pesoPageSurface,
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.broken_image_outlined,
                              size: 36,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: PesoTokens.bodySmall.copyWith(
                  color: context.pesoTextPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    caption,
                    style: PesoTokens.bodySmall.copyWith(
                      color: context.pesoTextMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // EMPLOYER PARTNERS
  // ==========================================
  String _partnerSlug(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');

  String _normalizedPartnerName(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  List<_LandingJob> _jobsForPartner(String name) {
    final partner = _normalizedPartnerName(name);
    if (partner.isEmpty) return const [];
    return _featuredJobs.where((job) {
      final company = _normalizedPartnerName(job.company);
      return company == partner ||
          company.startsWith('$partner ') ||
          partner.startsWith('$company ');
    }).toList();
  }

  Widget _partnerLogoImage(String source, String name) {
    final isAsset = source.startsWith('asset:');
    final imagePath = isAsset ? source.substring(6) : source;
    if (imagePath.isEmpty) {
      return Center(
        child: Text(
          name,
          textAlign: TextAlign.center,
          style: PesoTokens.bodySmall.copyWith(color: context.pesoTextMuted),
        ),
      );
    }

    Widget fallback(
      BuildContext context,
      Object error,
      StackTrace? stackTrace,
    ) {
      return Center(
        child: Text(
          name,
          textAlign: TextAlign.center,
          style: PesoTokens.bodySmall.copyWith(color: context.pesoTextMuted),
        ),
      );
    }

    return isAsset
        ? Image.asset(
            imagePath,
            fit: BoxFit.contain,
            cacheWidth: 340,
            errorBuilder: fallback,
          )
        : Image.network(
            imagePath,
            fit: BoxFit.contain,
            cacheWidth: 340,
            errorBuilder: fallback,
          );
  }

  void _showPartnerDetails({
    required String name,
    required String imageSource,
    String? websiteUrl,
  }) {
    final jobs = _jobsForPartner(name);
    final website = Uri.tryParse(websiteUrl?.trim() ?? '');
    final safeWebsite =
        website != null && website.scheme == 'https' && website.host.isNotEmpty
        ? website
        : null;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: ValueKey<String>('partner-detail-${_partnerSlug(name)}'),
        title: Row(
          children: [
            SizedBox(
              width: 72,
              height: 56,
              child: _partnerLogoImage(imageSource, name),
            ),
            const SizedBox(width: PesoTokens.spacingMD),
            Expanded(
              child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Current PESO vacancies',
                  style: PesoTokens.bodyLarge.copyWith(
                    color: PesoTokens.brandGreen,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: PesoTokens.spacingSM),
                if (jobs.isEmpty)
                  Text(
                    'No current vacancies for $name are published here yet. '
                    'Check PESO Montalban for verified hiring updates.',
                    style: PesoTokens.bodyMedium.copyWith(
                      color: context.pesoTextMuted,
                    ),
                  )
                else
                  for (final job in jobs) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(
                        bottom: PesoTokens.spacingSM,
                      ),
                      padding: const EdgeInsets.all(PesoTokens.spacingMD),
                      decoration: BoxDecoration(
                        color: dialogContext.pesoRaisedSurface,
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusCard,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            job.title,
                            style: PesoTokens.bodyMedium.copyWith(
                              color: dialogContext.pesoTextPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (job.location.trim().isNotEmpty) job.location,
                              job.categoryLabel,
                              if (job.vacancies != null)
                                '${job.vacancies} openings',
                            ].join(' • '),
                            style: PesoTokens.bodySmall.copyWith(
                              color: dialogContext.pesoTextMuted,
                            ),
                          ),
                          if (job.description.trim().isNotEmpty) ...[
                            const SizedBox(height: PesoTokens.spacingSM),
                            Text(
                              job.description,
                              style: PesoTokens.bodySmall.copyWith(
                                color: dialogContext.pesoTextSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
        actions: [
          if (safeWebsite != null)
            TextButton.icon(
              onPressed: () =>
                  launchUrl(safeWebsite, mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Visit website'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildPartnersStrip() {
    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return Container(
      width: double.infinity,
      color: context.pesoPageSurface,
      padding: EdgeInsets.symmetric(
        vertical: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing3XL,
        horizontal: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      child: Column(
        children: [
          Text(
            'Our Employer Partners',
            textAlign: TextAlign.center,
            style: PesoTokens.headlineLarge.copyWith(
              color: context.pesoTextPrimary,
              fontSize: isMobile ? 28 : 34,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Click any partner establishment to view PESO Montalban hiring details.',
            textAlign: TextAlign.center,
            style: PesoTokens.bodyMedium.copyWith(color: context.pesoTextMuted),
          ),
          const SizedBox(height: PesoTokens.spacing2XL),
          PesoMarquee(
            key: const ValueKey<String>('home-partner-carousel'),
            height: 116,
            gap: 16,
            speed: 32,
            reverse: true,
            semanticLabel: 'Our Employer Partners',
            pauseOnHover: true,
            showControls: true,
            stepExtent: (isMobile ? 140 : 168) + 16,
            children: [
              if (!_partnersConfigured && _managedPartners.isEmpty)
                for (final partner in PesoImageAssets.partnerLogos)
                  _buildPartnerLogoCard(partner.name, partner.asset, isMobile),
              if (_partnersConfigured || _managedPartners.isNotEmpty)
                for (final partner in _managedPartners)
                  _buildManagedPartnerCard(partner, isMobile),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPartnerLogoCard(String name, String asset, bool isMobile) {
    final borderRadius = BorderRadius.circular(PesoTokens.radiusCard);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('partner-logo-${_partnerSlug(name)}'),
        borderRadius: borderRadius,
        onTap: () =>
            _showPartnerDetails(name: name, imageSource: 'asset:$asset'),
        child: Ink(
          width: isMobile ? 140 : 168,
          height: 104,
          padding: const EdgeInsets.all(PesoTokens.spacingMD),
          decoration: BoxDecoration(
            color: context.pesoSurface,
            borderRadius: borderRadius,
            border: Border.all(color: context.pesoBorder),
            boxShadow: PesoTokens.shadowSM,
          ),
          child: Tooltip(
            message: name,
            child: _partnerLogoImage('asset:$asset', name),
          ),
        ),
      ),
    );
  }

  Widget _buildManagedPartnerCard(Map<String, dynamic> partner, bool isMobile) {
    final rawName = partner['name']?.toString().trim() ?? '';
    final name = rawName.isEmpty ? 'Employer' : rawName;
    final imageUrl = partner['logoUrl']?.toString() ?? '';
    final borderRadius = BorderRadius.circular(PesoTokens.radiusCard);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('partner-logo-${_partnerSlug(name)}'),
        borderRadius: borderRadius,
        onTap: () => _showPartnerDetails(
          name: name,
          imageSource: imageUrl,
          websiteUrl: partner['websiteUrl']?.toString(),
        ),
        child: Ink(
          width: isMobile ? 140 : 168,
          height: 104,
          padding: const EdgeInsets.all(PesoTokens.spacingMD),
          decoration: BoxDecoration(
            color: context.pesoSurface,
            borderRadius: borderRadius,
            border: Border.all(color: context.pesoBorder),
            boxShadow: PesoTokens.shadowSM,
          ),
          child: Tooltip(
            message: name,
            child: _partnerLogoImage(imageUrl, name),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // TAB 3: HISTORY PAGE
  // ==========================================
  Widget _buildHistoryPage() {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < PesoTokens.breakpointCompact;

    return Container(
      color: context.pesoPageSurface,
      padding: EdgeInsets.fromLTRB(
        isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing3XL,
        isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        PesoTokens.spacing3XL,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScrollReveal(
                scrollController: _scrollController,
                beginOffset: const Offset(-0.035, 0),
                child: _ScrollGlow(
                  scrollController: _scrollController,
                  borderRadius: PesoTokens.radiusContainer,
                  child: _buildHistoryIntro(isMobile),
                ),
              ),
              const SizedBox(height: PesoTokens.spacing3XL),
              ScrollReveal(
                scrollController: _scrollController,
                beginOffset: const Offset(0.035, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Milestones along the way',
                      style: PesoTokens.headlineLarge.copyWith(
                        color: context.pesoTextPrimary,
                        fontSize: isMobile ? 26 : 34,
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingSM),
                    Text(
                      'Verified national legal milestones for public employment services. These are not dates of local PESO office establishment.',
                      style: PesoTokens.bodyMedium.copyWith(
                        color: context.pesoTextMuted,
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingLG),
                    for (
                      var index = 0;
                      index < _historyMilestones.length;
                      index++
                    )
                      _HistoryMilestone(
                        milestone: _historyMilestones[index],
                        isLast: index == _historyMilestones.length - 1,
                        scrollController: _scrollController,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: PesoTokens.spacingLG),
              ScrollReveal(
                scrollController: _scrollController,
                beginOffset: const Offset(-0.035, 0),
                child: _ScrollGlow(
                  scrollController: _scrollController,
                  borderRadius: PesoTokens.radiusContainer,
                  child: _buildHistoryClosing(isMobile),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryIntro(bool isMobile) {
    return Container(
      padding: EdgeInsets.all(
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing3XL,
      ),
      decoration: BoxDecoration(
        color: context.pesoSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: context.pesoBorder),
        boxShadow: PesoTokens.shadowSM,
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _historyIntroVisual(isMobile),
                const SizedBox(height: PesoTokens.spacingLG),
                _historyIntroCopy(isMobile),
              ],
            )
          : Row(
              children: [
                _historyIntroVisual(isMobile),
                const SizedBox(width: PesoTokens.spacing2XL),
                Expanded(child: _historyIntroCopy(isMobile)),
              ],
            ),
    );
  }

  Widget _historyIntroVisual(bool isMobile) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
      child: SizedBox(
        width: isMobile ? double.infinity : 300,
        height: 164,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(PesoImageAssets.heroBanner, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC102E25)],
                ),
              ),
            ),
            const Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: EdgeInsets.all(PesoTokens.spacingMD),
                child: Text(
                  'PESO Montalban • Rodriguez, Rizal',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyIntroCopy(bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'OUR STORY',
          style: PesoTokens.labelMedium.copyWith(
            color: context.pesoAccent,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'A bridge to opportunity.',
          style: PesoTokens.displaySmall.copyWith(
            color: context.pesoTextPrimary,
            fontSize: isMobile ? 31 : 40,
            height: 1.1,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'The public employment service framework behind local PESO programs and jobseeker support.',
          style: PesoTokens.bodyLarge.copyWith(color: context.pesoTextMuted),
        ),
        const SizedBox(height: PesoTokens.spacingLG),
        Wrap(
          spacing: PesoTokens.spacingSM,
          runSpacing: PesoTokens.spacingSM,
          children: const [
            _HistoryLawChip(label: 'RA 8759 • 2000'),
            _HistoryLawChip(label: 'RA 10691 • 2015'),
            _HistoryLawChip(label: 'RA 11261 • 2019'),
            _HistoryLawChip(label: 'RA 11812 • 2022'),
          ],
        ),
      ],
    );
  }

  Widget _buildHistoryClosing(bool isMobile) {
    return Container(
      padding: EdgeInsets.all(
        isMobile ? PesoTokens.spacingLG : PesoTokens.spacing2XL,
      ),
      decoration: BoxDecoration(
        color: PesoTokens.brandGreenDark,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _historyClosingCopy(),
                const SizedBox(height: PesoTokens.spacingLG),
                _historyJobsButton(),
              ],
            )
          : Row(
              children: [
                Expanded(child: _historyClosingCopy()),
                const SizedBox(width: PesoTokens.spacingLG),
                _historyJobsButton(),
              ],
            ),
    );
  }

  Widget _historyClosingCopy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'The work continues.',
          style: PesoTokens.headlineMedium.copyWith(color: Colors.white),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'Explore current opportunities and take your next step with PESO Montalban.',
          style: PesoTokens.bodyMedium.copyWith(
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
      ],
    );
  }

  Widget _historyJobsButton() {
    return FilledButton.icon(
      onPressed: () {
        setState(() => _activePageIndex = 1);
        _scrollToTop();
      },
      icon: const Icon(Icons.work_outline_rounded),
      label: const Text('Explore jobs'),
      style: FilledButton.styleFrom(
        backgroundColor: context.isPesoDark
            ? PesoTheme.darkAccent
            : Colors.white,
        foregroundColor: context.isPesoDark
            ? Colors.white
            : PesoTokens.brandGreenDark,
      ),
    );
  }

  // ==========================================
  // TAB 4: DEDICATED ABOUT PAGE
  // ==========================================
  Widget _buildDedicatedAboutPage() {
    return Column(
      children: [
        ScrollReveal(
          scrollController: _scrollController,
          beginOffset: const Offset(-0.035, 0),
          child: _buildAboutSection(),
        ),
        ScrollReveal(
          scrollController: _scrollController,
          beginOffset: const Offset(0.035, 0),
          child: _buildWhyChooseUs(),
        ),
        ScrollReveal(
          scrollController: _scrollController,
          beginOffset: const Offset(-0.035, 0),
          child: _buildDevelopers(),
        ),
      ],
    );
  }

  // ==========================================
  // SHARED SECTIONS
  // ==========================================

  Widget _buildHowItWorks() {
    return JobKonekTutorial(
      headingKey: _tourHowItWorks,
      onExploreJobs: _openJobSearch,
      onCreateAccount: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const AuthPage(initialIsLogin: false),
        ),
      ),
      onSignIn: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AuthPage(initialIsLogin: true)),
      ),
    );
  }

  Widget _buildFaq() {
    const questions = <({String question, String answer})>[
      (
        question: 'How do I create an account?',
        answer: 'Choose Create an account, enter your real details, accept the Terms and Privacy Notice, and verify your email before continuing.',
      ),
      (
        question: 'Do I need to complete my resume and NSRP Form 1?',
        answer: 'Prepare and save your resume and NSRP Form 1. The form will tell you which required fields still need attention before you continue.',
      ),
      (
        question: 'How do I apply for a job?',
        answer: 'Browse an active PESO posting, read the employer qualifications and vacancy details, open the screening questions, and submit if the app confirms you are eligible.',
      ),
      (
        question: 'Where can I check my application?',
        answer: 'Open Outcomes in your signed-in jobseeker workspace to review saved application records and the latest status available from PESO.',
      ),
      (
        question: 'Does a compatibility score mean I am hired?',
        answer: 'No. Compatibility or readiness information is advisory decision-support only. It does not guarantee a job, referral, or interview; hiring decisions belong to the employer and relevant PESO process.',
      ),
    ];

    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return Container(
      key: const Key('jobkonek-faq'),
      width: double.infinity,
      color: context.pesoPageSurface,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        vertical: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing4XL,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Frequently Asked Questions',
                style: PesoTokens.headlineLarge.copyWith(
                  color: context.pesoTextPrimary,
                ),
              ),
              const SizedBox(height: PesoTokens.spacingSM),
              Text(
                'Quick answers to help you use PESO JobKonek.',
                style: PesoTokens.bodyLarge.copyWith(
                  color: context.pesoTextMuted,
                ),
              ),
              const SizedBox(height: PesoTokens.spacingLG),
              for (var index = 0; index < questions.length; index++)
                ScrollReveal(
                  key: ValueKey<String>('jobkonek-faq-reveal-$index'),
                  scrollController: _scrollController,
                  delay: Duration(milliseconds: (index % 3) * 70),
                  zoom: true,
                  child: HoverGlow(
                    glowColor: context.pesoAccent,
                    borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                    child: Card(
                      key: ValueKey<String>('jobkonek-faq-item-$index'),
                      margin: const EdgeInsets.only(
                        bottom: PesoTokens.spacingSM,
                      ),
                      elevation: 0,
                      color: context.pesoSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusMD,
                        ),
                        side: BorderSide(color: context.pesoBorder),
                      ),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(
                          horizontal: PesoTokens.spacingLG,
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          PesoTokens.spacingLG,
                          0,
                          PesoTokens.spacingLG,
                          PesoTokens.spacingLG,
                        ),
                        title: Text(
                          questions[index].question,
                          style: PesoTokens.labelLarge.copyWith(
                            color: context.pesoTextPrimary,
                          ),
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              questions[index].answer,
                              style: PesoTokens.bodyMedium.copyWith(
                                color: context.pesoTextSecondary,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openInstallLink() async {
    await launchUrl(
      Uri.parse(_pesoAppInstallLink),
      mode: LaunchMode.externalApplication,
    );
  }

  Widget _buildDownloadApp() {
    const backgroundColor = Color(0xFF115D3B);
    final screenWidth = MediaQuery.sizeOf(context).width;
    return Container(
      key: const Key('peso-download-app'),
      width: double.infinity,
      decoration: const BoxDecoration(color: backgroundColor),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        children: [
          Positioned(
            top: -105,
            right: screenWidth < 600 ? -185 : -80,
            width: screenWidth < 600 ? 360 : 460,
            height: screenWidth < 600 ? 360 : 460,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.24,
                child: _RotatingBackgroundLogo(
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.mode(
                      backgroundColor,
                      BlendMode.multiply,
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        'lib/assets/peso_app_icon.png',
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: screenWidth < 600 ? 20 : 38,
              vertical: screenWidth < 600 ? 36 : 44,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1220),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isStacked = constraints.maxWidth < 860;
                    final intro = Expanded(
                      child: _buildDownloadIntro(isCompact: screenWidth < 600),
                    );
                    final installSteps = Expanded(
                      child: _buildDownloadStepsPanel(),
                    );
                    if (isStacked) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildDownloadIntro(isCompact: screenWidth < 360),
                          const SizedBox(height: PesoTokens.spacingXL),
                          _buildDownloadStepsPanel(),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        intro,
                        const SizedBox(width: PesoTokens.spacingXL),
                        installSteps,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadIntro({required bool isCompact}) {
    const white = Colors.white;
    return ScrollReveal(
      key: const ValueKey<String>('download-left-slide-reveal'),
      scrollController: _scrollController,
      beginOffset: const Offset(-0.045, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScrollReveal(
            key: const ValueKey<String>('download-badge-fade-up'),
            scrollController: _scrollController,
            delay: const Duration(milliseconds: 60),
            beginOffset: const Offset(0, 0.04),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.phone_android_rounded, size: 14, color: white),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Works in any phone browser',
                      style: TextStyle(
                        color: white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          ScrollReveal(
            key: const ValueKey<String>('download-heading-fade-up'),
            scrollController: _scrollController,
            delay: const Duration(milliseconds: 120),
            beginOffset: const Offset(0, 0.045),
            child: Text(
              'Use JobKonek on your phone',
              style: PesoTokens.headlineLarge.copyWith(
                color: white,
                fontSize: isCompact ? 30 : 32,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ScrollReveal(
            key: const ValueKey<String>('download-description-fade-up'),
            scrollController: _scrollController,
            delay: const Duration(milliseconds: 180),
            beginOffset: const Offset(0, 0.045),
            // The QR and button now download the published Android app.
            child: const Text(
              "For Montalban jobseekers. Scan the QR code with your phone's camera to download the JobKonek Android app, or tap the button below.",
              style: TextStyle(
                color: Color(0xFFE0F0E7),
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          ScrollReveal(
            key: const ValueKey<String>('download-action-row-fade-up'),
            scrollController: _scrollController,
            delay: const Duration(milliseconds: 240),
            beginOffset: const Offset(0, 0.045),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final qrSize = (constraints.maxWidth * 0.48)
                    .clamp(112.0, 150.0)
                    .toDouble();
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _PesoQrCode(
                        key: const Key('peso-download-qr-code'),
                        size: qrSize,
                      ),
                      const SizedBox(height: PesoTokens.spacingMD),
                      _buildDownloadAction(),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          ScrollReveal(
            key: const ValueKey<String>('download-desktop-note-fade-up'),
            scrollController: _scrollController,
            delay: const Duration(milliseconds: 300),
            beginOffset: const Offset(0, 0.045),
            child: _buildDesktopDownloadNote(),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadAction() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 230,
          child: ElevatedButton.icon(
            key: const Key('peso-download-android-button'),
            onPressed: () => unawaited(_openInstallLink()),
            icon: const Icon(Icons.open_in_new_rounded, size: 17),
            label: const Text('Download Android app'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFFCF47),
              foregroundColor: const Color(0xFF182A20),
              minimumSize: const Size(230, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
              elevation: 0,
            ),
          ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        const SizedBox(
          width: 230,
          child: Text(
            'After downloading, allow your phone to install apps from this source when prompted, then open the downloaded file to install JobKonek.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFD2E7DB),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopDownloadNote() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: Color(0xFFFFCF47),
            child: Icon(
              Icons.desktop_windows_rounded,
              color: Color(0xFF0F2A1E),
              size: 16,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'On a computer? ',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: 'Use this website directly, or visit the PESO Montalban Office desk for assisted NSRP registration.',
                  ),
                ],
              ),
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadStepsPanel() {
    const steps = [
      (
        icon: Icons.qr_code_scanner_rounded,
        title: 'Scan the QR code',
        description: 'Point your phone camera (or Google Lens) at the QR code and tap the link that appears.',
      ),
      (
        icon: Icons.person_add_alt_1_rounded,
        title: 'Create your account',
        description: 'Open PESO JobKonek, create your applicant account, and complete your NSRP Form I & AI Job Match.',
      ),
      (
        icon: Icons.add_to_home_screen_rounded,
        title: 'Add it to your home screen',
        description: 'In Chrome, tap the ⋮ menu, then Add to Home screen. JobKonek opens like an app next time.',
      ),
      (
        icon: Icons.login_rounded,
        title: 'Sign in anytime',
        description:
            'Your account works the same on your phone and on a computer.',
      ),
    ];
    return ScrollReveal(
      key: const ValueKey<String>('download-right-slide-reveal'),
      scrollController: _scrollController,
      beginOffset: const Offset(0.045, 0),
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFF09281D),
          borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A00180F),
              blurRadius: 22,
              offset: Offset(0, 9),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScrollReveal(
              key: const ValueKey<String>(
                'download-install-heading-slide-reveal',
              ),
              scrollController: _scrollController,
              delay: const Duration(milliseconds: 80),
              beginOffset: const Offset(-0.045, 0.04),
              child: const Text(
                'How to use it on your phone',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Works on Android and iPhone. No download needed.',
              style: TextStyle(
                color: Color(0xFFC5DFD0),
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: PesoTokens.spacingMD),
            for (var index = 0; index < steps.length; index++)
              ScrollReveal(
                key: ValueKey<String>('download-install-step-$index'),
                scrollController: _scrollController,
                delay: Duration(milliseconds: 140 + index * 90),
                beginOffset: const Offset(0, 0.045),
                child: _buildDownloadStep(
                  number: index + 1,
                  icon: steps[index].icon,
                  title: steps[index].title,
                  description: steps[index].description,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDownloadStep({
    required int number,
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.10),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Center(
                    child: Icon(icon, color: const Color(0xFF70D69B), size: 17),
                  ),
                ),
                Positioned(
                  right: -3,
                  top: -3,
                  child: Container(
                    width: 15,
                    height: 15,
                    decoration: const BoxDecoration(
                      color: Color(0xFF16A36A),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$number',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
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
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    color: Color(0xFFC5DFD0),
                    fontSize: 10.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters({bool isDedicated = false}) {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < PesoTokens.breakpointCompact;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        vertical: isDedicated ? PesoTokens.spacing3XL : PesoTokens.spacing2XL,
        horizontal: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      color: context.pesoPageSurface,
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: PesoTokens.maxContentWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isDedicated ? 'Live Job Board' : 'Featured PESO Listings',
              style: PesoTokens.headlineMedium.copyWith(
                color: context.pesoTextPrimary,
                fontSize: isMobile ? 24 : 30,
              ),
            ),
            const SizedBox(height: PesoTokens.spacingSM),
            Text(
              'Published PESO Montalban vacancies. Log in to see how well your profile matches and to apply.',
              style: PesoTokens.bodyMedium.copyWith(
                color: context.pesoTextMuted,
              ),
            ),
            const SizedBox(height: PesoTokens.spacingLG),
            Container(
              padding: isMobile
                  ? const EdgeInsets.all(PesoTokens.spacingSM)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: context.pesoSurface,
                borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
                border: Border.all(color: context.pesoBorder),
                boxShadow: PesoTokens.shadowSM,
              ),
              child: isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _jobSearchController,
                          onSubmitted: (_) => _openJobSearch(),
                          decoration: InputDecoration(
                            hintText: 'Search roles in Montalban...',
                            border: InputBorder.none,
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: context.pesoTextMuted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: PesoTokens.spacingMD,
                            ),
                          ),
                        ),
                        const SizedBox(height: PesoTokens.spacingSM),
                        FilledButton(
                          onPressed: _openJobSearch,
                          style: FilledButton.styleFrom(
                            backgroundColor: PesoTokens.brandGreen,
                            foregroundColor: PesoTokens.textOnGreen,
                            padding: const EdgeInsets.symmetric(
                              vertical: PesoTokens.spacingMD,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                PesoTokens.radiusButton,
                              ),
                            ),
                          ),
                          child: Text(
                            'Search jobs',
                            style: PesoTokens.buttonMedium,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _jobSearchController,
                            onSubmitted: (_) => _openJobSearch(),
                            decoration: InputDecoration(
                              hintText: 'Search roles in Montalban...',
                              border: InputBorder.none,
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                color: context.pesoTextMuted,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: PesoTokens.spacingLG,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(PesoTokens.spacingSM),
                          child: FilledButton(
                            onPressed: _openJobSearch,
                            style: FilledButton.styleFrom(
                              backgroundColor: PesoTokens.brandGreen,
                              foregroundColor: PesoTokens.textOnGreen,
                              padding: const EdgeInsets.symmetric(
                                horizontal: PesoTokens.spacingLG,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  PesoTokens.radiusButton,
                                ),
                              ),
                            ),
                            child: Text(
                              'Search jobs',
                              style: PesoTokens.buttonMedium,
                            ),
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

  Widget _buildRecommendedJobs() {
    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = isMobile
            ? PesoTokens.spacingMD
            : PesoTokens.spacing2XL;
        final contentWidth = (constraints.maxWidth - (horizontalPadding * 2))
            .clamp(0.0, PesoTokens.maxContentWidth)
            .toDouble();
        // Desktop shows a true three-card row, tablets two, phones one. The
        // cards share the available width instead of using a fixed 330px box.
        final grid = pesoListingGrid(
          availableWidth: contentWidth,
          spacing: PesoTokens.spacingLG,
        );
        final cardWidth = grid.cardWidth;

        return Container(
          color: context.pesoPageSurface,
          padding: EdgeInsets.only(
            bottom: PesoTokens.spacing3XL,
            left: horizontalPadding,
            right: horizontalPadding,
          ),
          width: double.infinity,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: contentWidth,
            child: Wrap(
              spacing: PesoTokens.spacingLG,
              runSpacing: PesoTokens.spacingLG,
              children: [
                if (_publicJobsLoading)
                  for (var i = 0; i < grid.columns; i++)
                    SizedBox(
                      width: cardWidth,
                      child: const PesoCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PesoSkeleton(width: 120, height: 12),
                            SizedBox(height: 14),
                            PesoSkeleton(height: 18),
                            SizedBox(height: 8),
                            PesoSkeleton(width: 180, height: 12),
                            SizedBox(height: 20),
                            PesoSkeleton(height: 56),
                          ],
                        ),
                      ),
                    )
                else if (_publicJobsError != null)
                  SizedBox(
                    width: contentWidth,
                    child: PesoErrorState(
                      title: 'Vacancies are not available right now',
                      message: _publicJobsError!,
                      onRetry: _loadPublicJobs,
                    ),
                  )
                else if (_featuredJobs.isEmpty)
                  SizedBox(
                    width: contentWidth,
                    child: const PesoEmptyState(
                      icon: Icons.work_outline_rounded,
                      title: 'No published vacancies yet',
                      message: 'No confirmed active PESO vacancies are currently published. Please check again soon.',
                    ),
                  )
                else
                  ..._featuredJobs.take(6).toList().asMap().entries.map((
                    entry,
                  ) {
                    final index = entry.key;
                    final job = entry.value;
                    return ScrollReveal(
                      key: ValueKey<String>('featured-job-${job.id}'),
                      scrollController: _scrollController,
                      delay: Duration(
                        milliseconds: (index % grid.columns) * 90,
                      ),
                      beginOffset: Offset(index.isEven ? -0.035 : 0.035, 0),
                      zoom: true,
                      child: SizedBox(
                        width: cardWidth,
                        child: _LandingJobCard(
                          job: job,
                          onApply: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const AuthPage(initialIsLogin: true),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAboutSection() {
    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    final image = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.asset(
              PesoImageAssets.aboutBanner,
              fit: BoxFit.contain,
              semanticLabel: 'PESO Montalban team at a Mega Job Fair, from the supplied reference',
              cacheWidth: isMobile ? 720 : 1100,
              errorBuilder: (_, _, _) =>
                  const Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'PESO Montalban Mega Job Fair',
          style: PesoTokens.bodySmall.copyWith(color: context.pesoTextMuted),
        ),
      ],
    );

    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'About JobKonek',
          style: PesoTokens.labelLarge.copyWith(
            color: context.pesoAccent,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingLG),
        Text(
          'Connecting Montalban jobseekers with opportunity.',
          style: PesoTokens.displayMedium.copyWith(
            color: context.pesoTextPrimary,
            fontSize: isMobile ? 30 : 40,
            height: 1.15,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingLG),
        Text(
          'JobKonek is a locally developed digital platform designed to support '
          'PESO Montalban. It helps jobseekers build an applicant profile and '
          'review available opportunities with qualification guidance.',
          style: PesoTokens.bodyLarge.copyWith(
            color: context.pesoTextSecondary,
            height: 1.55,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingMD),
        Text(
          'Its purpose is to complement public employment services and support '
          'local job referrals. JobKonek is not the official PhilJobNet or DOLE '
          'portal; applicants should confirm programs and requirements directly '
          'with PESO and the relevant government agency.',
          style: PesoTokens.bodyLarge.copyWith(
            color: context.pesoTextSecondary,
            height: 1.55,
          ),
        ),
      ],
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        vertical: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing4XL,
        horizontal: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      color: context.pesoPageSurface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: isMobile
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    image,
                    const SizedBox(height: PesoTokens.spacing2XL),
                    description,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: image),
                    const SizedBox(width: PesoTokens.spacing3XL),
                    Expanded(child: description),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildWhyChooseUs() {
    final features = [
      (
        badge: '01 • SMART MATCH',
        title: 'AI Skill Matching Engine',
        description: 'JobKonek reads your resume and NSRP Form 1, then compares your skills, education and experience with each PESO vacancy and explains the match.',
        footer: 'Explainable match score',
        icon: Icons.settings_rounded,
        footerIcon: Icons.bolt_rounded,
        accentColor: context.pesoAccent,
      ),
      (
        badge: '02 • UPSKILLING',
        title: 'Actionable Upskilling',
        description: 'Missing a requirement isn\'t a dead end. See which qualifications are missing, alternative roles that fit, and training suggestions such as TESDA courses.',
        footer: 'Skill-gap guidance',
        icon: Icons.school_rounded,
        footerIcon: Icons.lightbulb_outline_rounded,
        accentColor: PesoTokens.warningAmber,
      ),
      (
        badge: '03 • PESO-READY',
        title: 'Ready for PESO Review',
        description: 'Your resume, NSRP Form 1 and applications stay in one secure record. The IT Admin sends PESO Montalban an Excel report of applications for review.',
        footer: 'Organized PESO records',
        icon: Icons.fact_check_outlined,
        footerIcon: Icons.check_circle_outline_rounded,
        accentColor: Color(0xFF0F8278),
      ),
    ];

    return Container(
      padding: PesoTokens.horizontalPadding(context)
          .add(EdgeInsets.symmetric(vertical: PesoTokens.spacing4XL)),
      color: context.pesoPageSurface,
      width: double.infinity,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: PesoTokens.spacingMD,
              vertical: PesoTokens.spacingXS,
            ),
            decoration: BoxDecoration(
              color: PesoTokens.brandGreen.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
            ),
            child: Text(
              'WHY JOBKONEK',
              style: PesoTokens.labelSmall.copyWith(
                color: context.pesoAccent,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          Text(
            'The JobKonek Advantage',
            style: PesoTokens.headlineLarge.copyWith(
              color: context.pesoTextPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Text(
              'Built specifically for jobseekers of Rodriguez (Montalban), Rizal.',
              textAlign: TextAlign.center,
              style: PesoTokens.bodyMedium.copyWith(
                color: context.pesoTextSecondary,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacing2XL),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = PesoTokens.spacingLG;
              final columns = constraints.maxWidth >= 960
                  ? 3
                  : constraints.maxWidth >= 680
                  ? 2
                  : 1;
              final availableCardWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              final cardWidth = availableCardWidth > 360
                  ? 360.0
                  : availableCardWidth;

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                alignment: WrapAlignment.center,
                children: [
                  for (var index = 0; index < features.length; index++)
                    SizedBox(
                      width: cardWidth,
                      child: ScrollReveal(
                        key: ValueKey<String>('about-feature-$index'),
                        scrollController: _scrollController,
                        delay: Duration(milliseconds: index * 90),
                        beginOffset: Offset(index.isEven ? -0.035 : 0.035, 0),
                        zoom: true,
                        child: _AboutAdvantageCard(
                          badge: features[index].badge,
                          title: features[index].title,
                          description: features[index].description,
                          footer: features[index].footer,
                          icon: features[index].icon,
                          footerIcon: features[index].footerIcon,
                          accentColor: features[index].accentColor,
                          iconKey: ValueKey<String>(
                            'about-feature-icon-$index',
                          ),
                        ),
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

  Widget _buildDevelopers() {
    return Container(
      width: double.infinity,
      padding: PesoTokens.horizontalPadding(context)
          .add(EdgeInsets.symmetric(vertical: PesoTokens.spacing4XL)),
      color: context.pesoPageSurface,
      child: Column(
        children: [
          Text(
            'Project Developers',
            style: PesoTokens.headlineLarge.copyWith(
              color: context.pesoTextPrimary,
            ),
          ),
          const SizedBox(height: PesoTokens.spacing2XL),
          ConstrainedBox(
            // Same content width as the rest of the page.
            constraints: const BoxConstraints(
              maxWidth: PesoTokens.maxContentWidth,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = PesoTokens.spacingLG;
                final columns = constraints.maxWidth >= 1120
                    ? 4
                    : constraints.maxWidth >= 640
                    ? 2
                    : 1;
                final availableCardWidth =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                final cardWidth = availableCardWidth > 420
                    ? 420.0
                    : availableCardWidth;

                const names = [
                  'Josh Lander Ferrera',
                  'Lovely Anne C. Ilaya',
                  'Edward Marcelino',
                  'John Paul Cesneros',
                ];
                const roles = [
                  'Lead Full Stack Engineer & Architect',
                  'Full Stack & Lead UI/UX Designer',
                  'Full Stack Engineer (Core Functionalities)',
                  'Frontend Engineer & Documentation Lead',
                ];
                const descriptions = [
                  'The driving force behind the platform architecture, bridging backend logic, AI LLM integrations, and the Flutter web application.',
                  'Creates intuitive design systems and accessible web interfaces while contributing to full-stack frontend development.',
                  'Bridges frontend interfaces and backend databases, maintaining API routing and system stability.',
                  'Drives frontend UI implementation and technical documentation for municipal system compliance.',
                ];
                const images = [
                  'lib/assets/josh.png',
                  'lib/assets/ilaya.jpg',
                  'lib/assets/edward.png',
                  'lib/assets/cesneros.png',
                ];

                // Every card gets the height of the tallest content, so the
                // boxes line up with no empty space at the bottom.
                final textScaler = MediaQuery.textScalerOf(context);
                var cardHeight = 0.0;
                for (var index = 0; index < names.length; index++) {
                  final needed = _DeveloperProfileCardState.contentHeight(
                    width: cardWidth,
                    name: names[index],
                    role: roles[index],
                    description: descriptions[index],
                    textScaler: textScaler,
                  );
                  if (needed > cardHeight) cardHeight = needed;
                }

                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var index = 0; index < names.length; index++)
                      SizedBox(
                        key: ValueKey<String>('developer-card-$index'),
                        width: cardWidth,
                        height: cardHeight,
                        child: ScrollReveal(
                          key: ValueKey<String>('developer-reveal-$index'),
                          scrollController: _scrollController,
                          delay: Duration(milliseconds: (index % 2) * 90),
                          beginOffset: Offset(index.isEven ? -0.035 : 0.035, 0),
                          zoom: true,
                          child: _buildDeveloperCard(
                            width: cardWidth,
                            name: names[index],
                            role: roles[index],
                            description: descriptions[index],
                            imageAsset: images[index],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeveloperCard({
    required double width,
    required String name,
    required String role,
    required String description,
    String? imageAsset,
  }) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return _DeveloperProfileCard(
      width: width,
      name: name,
      initials: initials,
      role: role,
      description: description,
      imageAsset: imageAsset,
    );
  }
}

class _HistoryLawChip extends StatelessWidget {
  const _HistoryLawChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PesoTokens.spacingMD,
        vertical: PesoTokens.spacingSM,
      ),
      decoration: BoxDecoration(
        color: context.pesoSoftGreen,
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Text(
        label,
        style: PesoTokens.labelSmall.copyWith(
          color: context.isPesoDark
              ? PesoTheme.darkTextSecondary
              : PesoTokens.brandGreenDark,
        ),
      ),
    );
  }
}

// National legal milestones, not claims about PESO Montalban's establishment.
const List<_HistoryMilestoneData> _historyMilestones = [
  _HistoryMilestoneData(
    year: '2000',
    title: 'PESO Act of 1999 (RA 8759)',
    description: 'Republic Act No. 8759 established the public employment service network. The Act was approved in February 2000.',
    icon: Icons.account_balance_rounded,
    color: PesoTokens.brandGreen,
  ),
  _HistoryMilestoneData(
    year: '2015',
    title: 'Stronger Local PESO Network',
    description: 'Republic Act No. 10691 defined LGU and DOLE responsibilities for operating Public Employment Service Offices.',
    icon: Icons.hub_outlined,
    color: PesoTokens.infoBlue,
  ),
  _HistoryMilestoneData(
    year: '2019',
    title: 'First Time Jobseekers Assistance',
    description: 'Republic Act No. 11261 created a one-time waiver of eligible government pre-employment document fees, subject to conditions.',
    icon: Icons.verified_user_outlined,
    color: PesoTokens.warningAmber,
  ),
  _HistoryMilestoneData(
    year: '2022',
    title: 'Montalban Naming Legislation',
    description: 'Republic Act No. 11812 provides for renaming the Municipality of Rodriguez as Montalban, subject to a plebiscite.',
    icon: Icons.location_city_outlined,
    color: PesoTokens.brandGreen,
  ),
];

class _AboutAdvantageCard extends StatelessWidget {
  const _AboutAdvantageCard({
    required this.badge,
    required this.title,
    required this.description,
    required this.footer,
    required this.icon,
    required this.footerIcon,
    required this.accentColor,
    required this.iconKey,
  });

  final String badge;
  final String title;
  final String description;
  final String footer;
  final IconData icon;
  final IconData footerIcon;
  final Color accentColor;
  final Key iconKey;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(PesoTokens.radiusContainer);
    return HoverGlow(
      glowColor: accentColor,
      borderRadius: borderRadius,
      child: Container(
        constraints: const BoxConstraints(minHeight: 230),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: borderRadius,
          border: Border.all(color: context.pesoBorder),
          boxShadow: PesoTokens.shadowSM,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: accentColor),
            Padding(
              padding: const EdgeInsets.all(PesoTokens.spacingLG),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _AboutAdvantageIcon(
                        key: iconKey,
                        icon: icon,
                        color: accentColor,
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PesoTokens.spacingSM,
                          vertical: PesoTokens.spacingXS,
                        ),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(
                            PesoTokens.radiusFull,
                          ),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PesoTokens.labelSmall.copyWith(
                            color: accentColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PesoTokens.spacingMD),
                  Text(
                    title,
                    style: PesoTokens.headlineSmall.copyWith(
                      color: context.pesoTextPrimary,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.spacingSM),
                  Text(
                    description,
                    style: PesoTokens.bodySmall.copyWith(
                      color: context.pesoTextSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.spacingMD),
                  Divider(height: 1, color: context.pesoBorder),
                  const SizedBox(height: PesoTokens.spacingSM),
                  Row(
                    children: [
                      Icon(footerIcon, size: 15, color: accentColor),
                      const SizedBox(width: PesoTokens.spacingSM),
                      Expanded(
                        child: Text(
                          footer,
                          style: PesoTokens.labelSmall.copyWith(
                            color: accentColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutAdvantageIcon extends StatefulWidget {
  const _AboutAdvantageIcon({
    super.key,
    required this.icon,
    required this.color,
  });

  final IconData icon;
  final Color color;

  @override
  State<_AboutAdvantageIcon> createState() => _AboutAdvantageIconState();
}

class _AboutAdvantageIconState extends State<_AboutAdvantageIcon> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(
          0,
          _hovering && !reducedMotion ? -4 : 0,
          0,
        ),
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: _hovering ? 0.16 : 0.09),
          borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
          boxShadow: _hovering
              ? [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.24),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(widget.icon, color: widget.color, size: 19),
        ),
      ),
    );
  }
}

class _DeveloperProfileCard extends StatefulWidget {
  const _DeveloperProfileCard({
    required this.width,
    required this.name,
    required this.initials,
    required this.role,
    required this.description,
    this.imageAsset,
  });

  final double width;
  final String name;
  final String initials;
  final String role;
  final String description;
  final String? imageAsset;

  @override
  State<_DeveloperProfileCard> createState() => _DeveloperProfileCardState();
}

class _DeveloperProfileCardState extends State<_DeveloperProfileCard>
    with SingleTickerProviderStateMixin {
  static const _darkGlowGreen = Color(0xFF76E0A2);
  static const _darkReadableText = Color(0xFFE2F0E7);
  static const _darkHeadingText = Color(0xFFF4FFF7);
  static const _darkRoleText = Color(0xFF9BFFBD);

  // Layout values shared by the card and [contentHeight], so every card can
  // be given the height of the tallest one without guessing.
  static const double _verticalPadding = 24;
  static const double _avatarRing = 5 + 3; // inner padding + ring width
  static const double _avatarNameGap = 16;
  static const double _nameRoleGap = 4;
  static const double _roleDescriptionGap = 12;
  static const int _roleMaxLines = 3;
  static const int _descriptionMaxLines = 6;

  static double _horizontalPadding(double width) => width < 260 ? 16 : 20;
  static double _avatarRadius(double width) => width < 260 ? 36 : 44;

  static TextStyle _nameStyle(double width) => PesoTokens.headlineSmall
      .copyWith(fontSize: width < 260 ? 16 : (width < 300 ? 17 : 20));

  static TextStyle _roleStyle(double width) => PesoTokens.labelLarge.copyWith(
    fontWeight: FontWeight.w700,
    fontSize: width < 260 ? 12 : (width < 300 ? 13 : null),
  );

  static TextStyle _descriptionStyle(double width) =>
      PesoTokens.bodyMedium.copyWith(
        fontSize: width < 260 ? 12 : (width < 300 ? 13 : null),
        height: width < 260 ? 1.25 : (width < 300 ? 1.3 : 1.6),
      );

  /// Height a card of [width] needs to show its text without clipping.
  static double contentHeight({
    required double width,
    required String name,
    required String role,
    required String description,
    required TextScaler textScaler,
  }) {
    final textWidth = width - 2 * _horizontalPadding(width) - 4;
    double measure(String text, TextStyle style, [int? maxLines]) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: maxLines,
      )..layout(maxWidth: textWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    return 2 * _verticalPadding +
        2 * (_avatarRadius(width) + _avatarRing) +
        _avatarNameGap +
        measure(name, _nameStyle(width)) +
        _nameRoleGap +
        measure(role, _roleStyle(width), _roleMaxLines) +
        _roleDescriptionGap +
        measure(description, _descriptionStyle(width), _descriptionMaxLines) +
        // Frame and card borders.
        8;
  }

  late final AnimationController _glowController;
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate =
        context.isPesoDark && !MediaQuery.disableAnimationsOf(context);
    if (shouldAnimate && !_glowController.isAnimating) {
      _glowController.repeat(reverse: true);
    } else if (!shouldAnimate && _glowController.isAnimating) {
      _glowController.stop();
    }
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final borderRadius = BorderRadius.circular(PesoTokens.radiusContainer);
    final isDark = context.isPesoDark;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedBuilder(
        animation: _glowController,
        builder: (context, _) {
          final glow = isDark && !reducedMotion ? _glowController.value : 0.5;
          final glowColor = Color.lerp(
            PesoTheme.darkBorder,
            _darkGlowGreen,
            0.35 + glow * 0.55,
          )!;
          return Container(
            key: ValueKey<String>('developer-card-frame-${widget.name}'),
            width: widget.width,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: isDark ? Border.all(color: glowColor, width: 2) : null,
              boxShadow: isDark
                  ? [
                      BoxShadow(
                        color: _darkGlowGreen.withValues(
                          alpha: 0.12 + glow * 0.14,
                        ),
                        blurRadius: 12 + glow * 12,
                        spreadRadius: 1 + glow * 2,
                      ),
                    ]
                  : null,
            ),
            child: AnimatedContainer(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              width: widget.width,
              transform: Matrix4.translationValues(
                0,
                _hovering && !reducedMotion ? -4 : 0,
                0,
              ),
              decoration: BoxDecoration(
                color: context.pesoSurface,
                borderRadius: borderRadius,
                // In dark mode the glowing frame is the only visible border.
                border: Border.all(
                  color: _hovering
                      ? (isDark ? _darkGlowGreen : PesoTokens.brandGreen)
                      : (isDark ? Colors.transparent : context.pesoBorder),
                  width: _hovering ? 1.5 : 1,
                ),
                boxShadow: _hovering
                    ? [
                        BoxShadow(
                          color:
                              (isDark ? _darkGlowGreen : PesoTokens.brandGreen)
                                  .withValues(alpha: 0.28),
                          blurRadius: 28,
                          spreadRadius: 2,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : PesoTokens.shadowMD,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _horizontalPadding(widget.width),
                  vertical: _verticalPadding,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark
                              ? _darkGlowGreen
                              : PesoTokens.brandGreen,
                          width: 3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                (isDark
                                        ? _darkGlowGreen
                                        : PesoTokens.brandGreen)
                                    .withValues(alpha: 0.2),
                            blurRadius: 16,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: CircleAvatar(
                        radius: _avatarRadius(widget.width),
                        backgroundColor: context.pesoRaisedSurface,
                        backgroundImage: widget.imageAsset != null
                            ? AssetImage(widget.imageAsset!)
                            : null,
                        child: widget.imageAsset == null
                            ? Text(
                                widget.initials,
                                style: PesoTokens.headlineMedium.copyWith(
                                  fontSize: 30,
                                  color: isDark
                                      ? _darkReadableText
                                      : context.pesoTextMuted,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: _avatarNameGap),
                    Text(
                      widget.name,
                      textAlign: TextAlign.center,
                      style: _nameStyle(widget.width).copyWith(
                        color: isDark
                            ? _darkHeadingText
                            : context.pesoTextPrimary,
                      ),
                    ),
                    const SizedBox(height: _nameRoleGap),
                    Text(
                      widget.role,
                      textAlign: TextAlign.center,
                      style: _roleStyle(widget.width).copyWith(
                        color: isDark ? _darkRoleText : PesoTokens.brandGreen,
                      ),
                      maxLines: _roleMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: _roleDescriptionGap),
                    Text(
                      widget.description,
                      textAlign: TextAlign.center,
                      style: _descriptionStyle(widget.width).copyWith(
                        color: isDark
                            ? _darkReadableText
                            : context.pesoTextSecondary,
                      ),
                      maxLines: _descriptionMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LandingJob {
  const _LandingJob({
    required this.id,
    required this.title,
    required this.company,
    required this.location,
    required this.salary,
    required this.type,
    required this.tags,
    required this.categoryLabel,
    required this.logoUrl,
    required this.imageUrl,
    required this.description,
    required this.requirements,
    required this.vacancies,
    required this.isHistorical,
  });

  factory _LandingJob.fromApi(Map<String, dynamic> job) {
    final category = job['category']?.toString();
    final label = switch (category) {
      'local_recruitment_activity' => 'Local Recruitment Activity',
      'seap' => 'SEAP Program',
      'gip' => 'Government Internship Program (GIP)',
      _ => 'Walk-in Application',
    };
    final rawRequirements = job['requirements'];
    final requirements = rawRequirements is List
        ? rawRequirements
              .map((item) {
                if (item is Map) {
                  return (item['text'] ??
                          item['requirement'] ??
                          item['name'] ??
                          '')
                      .toString()
                      .trim();
                }
                return item.toString().trim();
              })
              .where((item) => item.isNotEmpty)
              .toList()
        : rawRequirements == null
        ? <String>[]
        : rawRequirements.toString().trim().isEmpty
        ? <String>[]
        : rawRequirements
              .toString()
              .split(RegExp(r'[\n;]'))
              .map((item) => item.trim())
              .where((item) => item.isNotEmpty)
              .toList();
    return _LandingJob(
      id: job['id']?.toString() ?? '',
      title: job['title']?.toString() ?? '',
      company: job['company']?.toString() ?? '',
      location: job['location']?.toString() ?? '',
      salary: job['salary']?.toString() ?? 'Not specified',
      type: job['employmentType']?.toString() ?? 'Not specified',
      tags: [label],
      categoryLabel: label,
      logoUrl: pesoJobLogoUrl(job),
      imageUrl: job['imageUrl']?.toString() ?? '',
      description: job['description']?.toString() ?? '',
      requirements: requirements,
      vacancies: int.tryParse(
        (job['vacancies'] ?? job['vacancyCount'] ?? '').toString(),
      ),
      isHistorical: job['isHistoricalListing'] == true,
    );
  }

  final String id;
  final String title;
  final String company;
  final String location;
  final String salary;
  final String type;
  final List<String> tags;
  final String categoryLabel;
  final String logoUrl;
  final String imageUrl;
  final String description;
  final List<String> requirements;
  final int? vacancies;
  final bool isHistorical;
}

class _LandingJobCard extends StatelessWidget {
  const _LandingJobCard({required this.job, required this.onApply});

  final _LandingJob job;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final logoAsset = PesoEmployerBranding.logoAssetForCompany(job.company);
    final logoWidth = logoAsset == PesoEmployerBranding.puregoldLogoAsset
        ? 82.0
        : 46.0;
    return HoverGlow(
      glowColor: context.pesoAccent,
      borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
      child: Container(
        padding: const EdgeInsets.all(PesoTokens.spacingLG),
        decoration: BoxDecoration(
          color: context.pesoSurface,
          borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
          border: Border.all(color: context.pesoBorder),
          boxShadow: PesoTokens.shadowSM,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (job.imageUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Image.network(
                        job.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            ColoredBox(
                              color: context.pesoPageSurface,
                              child: Center(
                                child: Icon(Icons.work_outline_rounded),
                              ),
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: PesoTokens.spacingMD),
                ],
                Row(
                  children: [
                    Container(
                      width: logoWidth,
                      height: 46,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: context.pesoRaisedSurface,
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusMD,
                        ),
                        border: Border.all(color: context.pesoBorder),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusSM,
                        ),
                        child: PesoEmployerLogo(
                          company: job.company,
                          logoUrl: job.logoUrl,
                          size: 24,
                        ),
                      ),
                    ),
                    const SizedBox(width: PesoTokens.spacingMD),
                    Expanded(
                      child: Text(
                        job.company,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PesoTokens.labelLarge.copyWith(
                          color: context.pesoTextSecondary,
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PesoTokens.spacingSM,
                          vertical: PesoTokens.space1,
                        ),
                        decoration: BoxDecoration(
                          color: context.pesoSoftGreen,
                          borderRadius: BorderRadius.circular(
                            PesoTokens.radiusFull,
                          ),
                        ),
                        child: Text(
                          job.type,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PesoTokens.labelSmall.copyWith(
                            color: context.pesoAccent,
                          ),
                        ),
                      ),
                    ),
                    if (job.isHistorical) ...[
                      const SizedBox(width: PesoTokens.spacingSM),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PesoTokens.spacingSM,
                          vertical: PesoTokens.space1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.tertiaryContainer,
                          borderRadius: BorderRadius.circular(
                            PesoTokens.radiusFull,
                          ),
                        ),
                        child: Text(
                          'HISTORICAL',
                          style: PesoTokens.labelSmall.copyWith(
                            color: colors.onTertiaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: PesoTokens.spacingLG),
                Text(
                  job.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PesoTokens.headlineSmall.copyWith(
                    color: context.pesoTextPrimary,
                    fontSize: 21,
                  ),
                ),
                if (job.isHistorical) ...[
                  const SizedBox(height: PesoTokens.spacingSM),
                  Text(
                    'Previously listed; current availability is not confirmed.',
                    style: PesoTokens.bodySmall.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: PesoTokens.spacingSM),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 17,
                      color: context.pesoTextMuted,
                    ),
                    const SizedBox(width: PesoTokens.spacingXS),
                    Expanded(
                      child: Text(
                        job.location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PesoTokens.bodySmall.copyWith(
                          color: context.pesoTextMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PesoTokens.spacingLG),
                Row(
                  children: [
                    Icon(
                      Icons.groups_outlined,
                      size: 17,
                      color: context.pesoTextMuted,
                    ),
                    const SizedBox(width: PesoTokens.spacingXS),
                    Expanded(
                      child: Text(
                        job.vacancies == null || job.vacancies! < 1
                            ? 'Vacancy count not specified'
                            : '${job.vacancies} ${job.vacancies == 1 ? 'vacancy' : 'vacancies'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PesoTokens.bodySmall.copyWith(
                          color: context.pesoTextMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (job.description.trim().isNotEmpty) ...[
                  const SizedBox(height: PesoTokens.spacingMD),
                  Text(
                    'ROLE DESCRIPTION',
                    style: PesoTokens.labelSmall.copyWith(
                      letterSpacing: 0.7,
                      color: context.pesoTextMuted,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.space1),
                  Text(
                    job.description.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: PesoTokens.bodySmall.copyWith(
                      color: context.pesoTextSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
                if (job.requirements.isNotEmpty) ...[
                  const SizedBox(height: PesoTokens.spacingMD),
                  Text(
                    'KEY REQUIREMENTS',
                    style: PesoTokens.labelSmall.copyWith(
                      letterSpacing: 0.7,
                      color: context.pesoTextMuted,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.space1),
                  for (final requirement in job.requirements.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• '),
                          Expanded(
                            child: Text(
                              requirement,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: PesoTokens.bodySmall.copyWith(
                                color: context.pesoTextSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (job.tags.isNotEmpty) ...[
                  const SizedBox(height: PesoTokens.spacingLG),
                  Wrap(
                    spacing: PesoTokens.spacingSM,
                    runSpacing: PesoTokens.spacingSM,
                    children: job.tags
                        .map(
                          (tag) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PesoTokens.spacingSM,
                              vertical: PesoTokens.space1,
                            ),
                            decoration: BoxDecoration(
                              color: context.pesoRaisedSurface,
                              borderRadius: BorderRadius.circular(
                                PesoTokens.radiusFull,
                              ),
                              border: Border.all(color: context.pesoBorder),
                            ),
                            child: Text(tag, style: PesoTokens.labelSmall),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: PesoTokens.spacingMD),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: job.isHistorical ? null : onApply,
                  icon: Icon(
                    job.isHistorical
                        ? Icons.info_outline_rounded
                        : Icons.arrow_forward_rounded,
                    size: 18,
                  ),
                  label: Text(
                    job.isHistorical
                        ? 'Historical listing — verify with PESO'
                        : 'View and apply',
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: PesoTokens.brandGreen,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryMilestoneData {
  const _HistoryMilestoneData({
    required this.year,
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
  });

  final String year;
  final String title;
  final String description;
  final IconData icon;
  final Color color;
}

class _HistoryMilestone extends StatelessWidget {
  const _HistoryMilestone({
    required this.milestone,
    required this.isLast,
    required this.scrollController,
  });

  final _HistoryMilestoneData milestone;
  final bool isLast;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsets.only(top: PesoTokens.spacingLG),
                  decoration: BoxDecoration(
                    color: milestone.color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: context.pesoPageSurface,
                      width: 3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: milestone.color.withValues(alpha: 0.3),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(
                        vertical: PesoTokens.spacingSM,
                      ),
                      color: context.pesoBorder,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: PesoTokens.spacingLG),
              child: _ScrollGlow(
                frameKey: ValueKey<String>(
                  'history-glow-frame-${milestone.year}',
                ),
                scrollController: scrollController,
                borderRadius: PesoTokens.radiusCard,
                child: Container(
                  padding: const EdgeInsets.all(PesoTokens.spacingLG),
                  decoration: BoxDecoration(
                    color: context.pesoSurface,
                    borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
                    border: Border.all(color: context.pesoBorder),
                    boxShadow: PesoTokens.shadowSM,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: PesoTokens.spacingMD,
                              vertical: PesoTokens.spacingXS,
                            ),
                            decoration: BoxDecoration(
                              color: milestone.color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(
                                PesoTokens.radiusFull,
                              ),
                            ),
                            child: Text(
                              milestone.year,
                              style: PesoTokens.labelLarge.copyWith(
                                color: milestone.color,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            milestone.icon,
                            color: milestone.color,
                            size: 21,
                          ),
                        ],
                      ),
                      const SizedBox(height: PesoTokens.spacingMD),
                      Text(
                        milestone.title,
                        style: PesoTokens.headlineSmall.copyWith(
                          color: context.pesoTextPrimary,
                          fontSize: 21,
                        ),
                      ),
                      const SizedBox(height: PesoTokens.spacingSM),
                      Text(
                        milestone.description,
                        style: PesoTokens.bodyMedium.copyWith(
                          color: context.pesoTextSecondary,
                          height: 1.55,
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
    );
  }
}

/// Wraps [child] with a soft light that "switches on" when the element first
/// scrolls into view, then keeps glowing brightest as it approaches the middle
/// of the viewport. Used by the History tab so sections illuminate on scroll.
class _ScrollGlow extends StatefulWidget {
  const _ScrollGlow({
    required this.scrollController,
    required this.child,
    this.frameKey,
    this.borderRadius = 24,
  });

  final ScrollController scrollController;
  final Widget child;
  final Key? frameKey;
  final double borderRadius;

  @override
  State<_ScrollGlow> createState() => _ScrollGlowState();
}

class _ScrollGlowState extends State<_ScrollGlow>
    with SingleTickerProviderStateMixin {
  final GlobalKey _contentKey = GlobalKey();
  final ValueNotifier<double> _centered = ValueNotifier<double>(0);
  late final AnimationController _pulse;
  late final Listenable _repaint;
  bool _hasEntered = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _repaint = Listenable.merge([_pulse, _centered]);
    widget.scrollController.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void didUpdateWidget(covariant _ScrollGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController == widget.scrollController) return;
    oldWidget.scrollController.removeListener(_update);
    widget.scrollController.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  void _update() {
    if (!mounted) return;
    final renderObject = _contentKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final top = renderObject.localToGlobal(Offset.zero).dy;
    final bottom = top + renderObject.size.height;
    final viewportHeight = MediaQuery.sizeOf(context).height;

    final center = top + renderObject.size.height / 2;
    final distance = (center - viewportHeight / 2).abs();
    _centered.value = (1 - distance / (viewportHeight * 0.6)).clamp(0.0, 1.0);

    if (!_hasEntered && top < viewportHeight * 0.95 && bottom > 0) {
      _hasEntered = true;
      if (!MediaQuery.disableAnimationsOf(context)) {
        _pulse.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_update);
    _pulse.dispose();
    _centered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _repaint,
      builder: (context, child) {
        final pulse = (1 - (2 * _pulse.value - 1).abs()).clamp(0.0, 1.0);
        final strength = (_centered.value * 0.55 + pulse * 0.85).clamp(
          0.0,
          1.0,
        );
        final glowColor = Color.lerp(
          context.pesoAccent,
          const Color(0xFFFFCF47),
          _centered.value,
        )!;
        final borderColor = Color.lerp(
          context.pesoBorder,
          glowColor,
          0.18 + 0.52 * strength,
        )!;
        return Container(
          key: widget.frameKey,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: strength <= 0.001
                ? const <BoxShadow>[]
                : [
                    BoxShadow(
                      color: glowColor.withValues(
                        alpha: 0.10 + 0.32 * strength,
                      ),
                      blurRadius: 6 + 34 * strength,
                      spreadRadius: 0.5 + 4 * strength,
                    ),
                  ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(color: borderColor, width: 1 + 0.5 * strength),
          ),
          child: child,
        );
      },
      child: KeyedSubtree(key: _contentKey, child: widget.child),
    );
  }
}

class _PesoGalleryItem {
  const _PesoGalleryItem({
    required this.asset,
    required this.tag,
    required this.category,
    required this.title,
    required this.description,
  });

  final String asset;
  final String tag;
  final String category;
  final String title;
  final String description;
}

class _PesoQrCode extends StatelessWidget {
  const _PesoQrCode({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'QR code to download the PESO JobKonek Android app',
      image: true,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
          border: Border.all(color: PesoTokens.brandGreenLight),
          boxShadow: PesoTokens.shadowSM,
        ),
        child: CustomPaint(painter: _PesoQrPainter(_pesoAppInstallLink)),
      ),
    );
  }
}

class _RotatingBackgroundLogo extends StatefulWidget {
  const _RotatingBackgroundLogo({required this.child});

  final Widget child;

  @override
  State<_RotatingBackgroundLogo> createState() =>
      _RotatingBackgroundLogoState();
}

class _RotatingBackgroundLogoState extends State<_RotatingBackgroundLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!kIsWeb || MediaQuery.disableAnimationsOf(context)) {
      _rotationController
        ..stop()
        ..value = 0;
    } else if (!_rotationController.isAnimating) {
      _rotationController.repeat();
    }
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return RotationTransition(
      key: const ValueKey<String>('peso-download-background-logo-rotation'),
      turns: _rotationController,
      child: widget.child,
    );
  }
}

/// Paints a real, scannable QR code (ISO/IEC 18004) for [data].
///
/// Encoding comes from the pure-Dart `qr` package. An earlier version drew a
/// decorative pattern that phone cameras could not read.
class _PesoQrPainter extends CustomPainter {
  _PesoQrPainter(this.data)
    : _image = QrImage(
        QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
      );

  final String data;
  final QrImage _image;

  /// Light modules on each side. Together with the white card padding this
  /// gives scanners the quiet zone the standard asks for.
  static const _quietModules = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final count = _image.moduleCount;
    final cell = size.shortestSide / (count + _quietModules * 2);
    final origin = cell * _quietModules;
    final darkPaint = Paint()..color = const Color(0xFF0F291E);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!_image.isDark(row, col)) continue;
        // +0.3 overlap hides hairline seams between neighbouring modules.
        canvas.drawRect(
          Rect.fromLTWH(
            origin + col * cell,
            origin + row * cell,
            cell + 0.3,
            cell + 0.3,
          ),
          darkPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PesoQrPainter oldDelegate) {
    return oldDelegate.data != data;
  }
}
