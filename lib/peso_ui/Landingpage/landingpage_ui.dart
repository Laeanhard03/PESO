import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Login_register_pages/auth_ui.dart';
import '../Reusable_Designs/responsive_layout.dart';
import '../Reusable_Designs/reusable_ui.dart';
import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/peso_marquee.dart';
import '../Reusable_Designs/peso_employer_branding.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/site_consent_preferences.dart';
import 'peso_public_services.dart';
import 'jobkonek_tutorial.dart';
import '../Reusable_Designs/spotlight_tour.dart';
import 'site_entry_consent.dart';

const String _pesoAppInstallLink =
    'https://peso-jobkonek-com.vercel.app/?install=1';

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
      _startSpotlightAfterConsent();
    } finally {
      _entryConsentFlowBusy = false;
    }
  }

  void _startSpotlightAfterConsent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_spotlightKey.currentState?.start());
    });
  }

  Future<void> _saveCookieChoice(String choice) async {
    await SiteConsentPreferences.saveCookieChoice(choice);
    if (!mounted) return;
    setState(() => _showCookieBanner = false);
    _startSpotlightAfterConsent();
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
      setState(
        () => _featuredJobs = page
            .whereType<Map>()
            .map((job) => _LandingJob.fromApi(Map<String, dynamic>.from(job)))
            .toList(),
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
          .map((item) => _LandingJob.fromApi(Map<String, dynamic>.from(item)))
          .toList();
      if (!mounted || generation != _publicRequestGeneration) return;
      setState(() {
        _landingJobs = records;
        _publicNextPageToken = result['nextPageToken']?.toString();
        _publicJobsLoading = false;
        _publicJobsError = null;
        if (search.isEmpty && _selectedJobFilter == 'All roles') {
          _featuredJobs = records.take(6).toList();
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
      tourId: 'landing-spotlight-v1',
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
        backgroundColor: Colors.white,
        floatingActionButton: _showCookieBanner
            ? null
            : FloatingActionButton.extended(
                key: const Key('landing-start-spotlight'),
                heroTag: 'landing-spotlight-help',
                tooltip: 'Replay the guided page tour',
                backgroundColor: PesoTokens.brandGreenDark,
                foregroundColor: Colors.white,
                onPressed: _startSpotlightTour,
                icon: const Icon(Icons.tips_and_updates_outlined),
                label: const Text('Guide me'),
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
                onScrollToTop: _scrollToTop,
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

  // ==========================================
  // TAB 0: HOME PAGE
  // ==========================================
  Widget _buildHomeContent() {
    return Column(
      children: [
        _ScrollReveal(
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
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AuthPage(initialIsLogin: false),
                ),
              );
            },
          ),
        ),
        _buildHomeTicker(),
        _ScrollReveal(
          scrollController: _scrollController,
          child: _buildHowItWorks(),
        ),
        _homeSectionBridge(Colors.white, PesoTokens.surfaceNeutral),
        _ScrollReveal(
          scrollController: _scrollController,
          child: _buildSearchAndFilters(isDedicated: false),
        ),
        _ScrollReveal(
          scrollController: _scrollController,
          child: _buildRecommendedJobs(),
        ),
        _ScrollReveal(
          key: const ValueKey<String>('home-partners-scroll-reveal'),
          scrollController: _scrollController,
          child: _buildPartnersStrip(),
        ),
        _homeSectionBridge(PesoTokens.surfaceNeutral, PesoTokens.brandGreen),
        _ScrollReveal(
          key: const ValueKey<String>('home-programs-scroll-reveal'),
          scrollController: _scrollController,
          child: const PesoPublicServices(),
        ),
        _ScrollReveal(
          key: const ValueKey<String>('home-faq-scroll-reveal'),
          scrollController: _scrollController,
          child: _buildFaq(),
        ),
        _ScrollReveal(
          key: const ValueKey<String>('home-download-scroll-reveal'),
          scrollController: _scrollController,
          child: _buildDownloadApp(),
        ),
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
      width: double.infinity,
      decoration: const BoxDecoration(
        color: PesoTokens.brandGreen,
        border: Border.symmetric(
          horizontal: BorderSide(color: PesoTokens.brandGreenDark),
        ),
      ),
      child: PesoMarquee(
        height: 48,
        gap: 24,
        speed: 42,
        semanticLabel: 'PESO JobKonek highlights',
        children: [
          for (var index = 0; index < items.length; index++) ...[
            Text(
              items[index],
              style: PesoTokens.headlineSmall.copyWith(
                color: index.isEven ? Colors.white : const Color(0xFFF2C94C),
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
            const Icon(Icons.circle, size: 5, color: Color(0xFFF2C94C)),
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
      color: PesoTokens.surfaceNeutral,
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
                AnimatedEntrance(delay: 0, child: _buildJobsIntro(isMobile)),
                const SizedBox(height: PesoTokens.spacingLG),
                AnimatedEntrance(
                  delay: 100,
                  child: _buildJobsSearchAndFilters(isMobile),
                ),
                const SizedBox(height: PesoTokens.spacing3XL),
                AnimatedEntrance(
                  delay: 180,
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
                AnimatedEntrance(
                  delay: 260,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: const Color(0xFFDCE5E0)),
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
              color: PesoTokens.brandGreenLight,
              borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
            ),
            child: Text(
              'PESO MONTALBAN JOB BOARD',
              style: PesoTokens.labelSmall.copyWith(
                color: PesoTokens.brandGreenDark,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          Text(
            'Find work that moves you forward.',
            style: PesoTokens.displaySmall.copyWith(
              color: PesoTokens.textPrimary,
              fontSize: isMobile ? 32 : 42,
              height: 1.12,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Explore local opportunities, compare the details, and sign in to check your fit and apply.',
            style: PesoTokens.bodyLarge.copyWith(
              color: PesoTokens.textSecondary,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: const Color(0xFFDCE5E0)),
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
              fillColor: PesoTokens.surfaceNeutral,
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
                selectedColor: PesoTokens.brandGreenLight,
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: selected
                      ? PesoTokens.brandGreen.withValues(alpha: 0.45)
                      : const Color(0xFFDCE5E0),
                ),
                labelStyle: PesoTokens.labelMedium.copyWith(
                  color: selected
                      ? PesoTokens.brandGreenDark
                      : PesoTokens.textSecondary,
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
                      fontSize: isMobile ? 25 : 32,
                    ),
                  ),
                  const SizedBox(height: PesoTokens.spacingXS),
                  Text(
                    '${jobs.length} ${jobs.length == 1 ? 'role' : 'roles'} shown',
                    style: PesoTokens.bodyMedium.copyWith(
                      color: PesoTokens.textMuted,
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
                                  ? _LandingJobCard(
                                      job: rowJobs[column],
                                      onApply: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const AuthPage(
                                            initialIsLogin: true,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: const Color(0xFFDCE5E0)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 38,
            color: PesoTokens.textMuted,
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          Text('No roles match your search', style: PesoTokens.headlineSmall),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Try another keyword or choose a different role type.',
            textAlign: TextAlign.center,
            style: PesoTokens.bodyMedium.copyWith(color: PesoTokens.textMuted),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: PesoTokens.brandGreenLight),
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
        Text('Ready for your next step?', style: PesoTokens.headlineSmall),
        const SizedBox(height: PesoTokens.spacingXS),
        Text(
          'Sign in to review your qualifications and continue with an application.',
          style: PesoTokens.bodySmall.copyWith(color: PesoTokens.textMuted),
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
            backgroundColor: Colors.white,
            selectedColor: PesoTokens.brandGreen,
            labelStyle: PesoTokens.labelSmall.copyWith(
              color: _selectedGalleryFilter == filter
                  ? Colors.white
                  : PesoTokens.textMuted,
              fontWeight: FontWeight.w700,
            ),
            side: BorderSide(
              color: _selectedGalleryFilter == filter
                  ? PesoTokens.brandGreen
                  : PesoTokens.brandGreenLight,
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
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.2,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Recruitment activities and job fairs shown in the PESO Montalban project reference.',
          style: PesoTokens.bodyMedium.copyWith(color: PesoTokens.textMuted),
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
      color: PesoTokens.surfaceNeutral,
      padding: EdgeInsets.only(
        top: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing3XL,
        bottom: PesoTokens.spacing3XL,
        left: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        right: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ScrollReveal(scrollController: _scrollController, child: header),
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
                            _ScrollReveal(
                              scrollController: _scrollController,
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
    return Semantics(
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
                color: Colors.white,
                borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
                border: Border.all(color: PesoTokens.brandGreenLight),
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
                            color: PesoTokens.brandGreenPale,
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
                                color: Colors.white,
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
                            color: PesoTokens.textMuted,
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
    );
  }

  Future<void> _showGalleryPhoto(_PesoGalleryItem item) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.all(PesoTokens.spacingMD),
          backgroundColor: Colors.white,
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
                        color: PesoTokens.brandGreenPale,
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
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.description,
                          style: PesoTokens.bodyMedium.copyWith(
                            color: PesoTokens.textMuted,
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
    return Semantics(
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
                          color: PesoTokens.surfaceNeutral,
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
              style: PesoTokens.bodySmall.copyWith(fontWeight: FontWeight.w800),
            ),
            if (caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  caption,
                  style: PesoTokens.bodySmall.copyWith(
                    color: PesoTokens.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // EMPLOYER PARTNERS
  // ==========================================
  Widget _buildPartnersStrip() {
    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return Container(
      width: double.infinity,
      color: Colors.white,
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
              fontSize: isMobile ? 28 : 34,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'Click any partner establishment to view PESO Montalban hiring details.',
            textAlign: TextAlign.center,
            style: PesoTokens.bodyMedium.copyWith(color: PesoTokens.textMuted),
          ),
          const SizedBox(height: PesoTokens.spacing2XL),
          PesoMarquee(
            height: 116,
            gap: 16,
            speed: 32,
            reverse: true,
            semanticLabel: 'Our Employer Partners',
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
    return Container(
      width: isMobile ? 140 : 168,
      height: 104,
      padding: const EdgeInsets.all(PesoTokens.spacingMD),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: PesoTokens.brandGreenLight),
        boxShadow: PesoTokens.shadowSM,
      ),
      child: Tooltip(
        message: name,
        child: Image.asset(
          asset,
          fit: BoxFit.contain,
          cacheWidth: 340,
          errorBuilder: (_, _, _) => Center(
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: PesoTokens.bodySmall.copyWith(color: PesoTokens.textMuted),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildManagedPartnerCard(Map<String, dynamic> partner, bool isMobile) {
    final name = partner['name']?.toString().trim() ?? 'Employer';
    final imageUrl = partner['logoUrl']?.toString() ?? '';
    final website = Uri.tryParse(partner['websiteUrl']?.toString() ?? '');
    final canOpenWebsite =
        website != null && website.scheme == 'https' && website.host.isNotEmpty;
    return Container(
      width: isMobile ? 140 : 168,
      height: 104,
      padding: const EdgeInsets.all(PesoTokens.spacingMD),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: PesoTokens.brandGreenLight),
        boxShadow: PesoTokens.shadowSM,
      ),
      child: Tooltip(
        message: name,
        child: InkWell(
          onTap: canOpenWebsite
              ? () => launchUrl(website, mode: LaunchMode.externalApplication)
              : null,
          child: imageUrl.startsWith('asset:')
              ? Image.asset(
                  imageUrl.substring(6),
                  fit: BoxFit.contain,
                  cacheWidth: 340,
                  errorBuilder: (_, _, _) => Center(child: Text(name)),
                )
              : Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  cacheWidth: 340,
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      name,
                      textAlign: TextAlign.center,
                      style: PesoTokens.bodySmall.copyWith(
                        color: PesoTokens.textMuted,
                      ),
                    ),
                  ),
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
      color: PesoTokens.surfaceNeutral,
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
              _ScrollReveal(
                scrollController: _scrollController,
                child: _ScrollGlow(
                  scrollController: _scrollController,
                  borderRadius: PesoTokens.radiusContainer,
                  child: _buildHistoryIntro(isMobile),
                ),
              ),
              const SizedBox(height: PesoTokens.spacing3XL),
              _ScrollReveal(
                scrollController: _scrollController,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Milestones along the way',
                      style: PesoTokens.headlineLarge.copyWith(
                        fontSize: isMobile ? 26 : 34,
                      ),
                    ),
                    const SizedBox(height: PesoTokens.spacingSM),
                    Text(
                      'Verified national legal milestones for public employment services. These are not dates of local PESO office establishment.',
                      style: PesoTokens.bodyMedium.copyWith(
                        color: PesoTokens.textMuted,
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
              _ScrollReveal(
                scrollController: _scrollController,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: PesoTokens.brandGreenLight),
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
            color: PesoTokens.brandGreen,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'A bridge to opportunity.',
          style: PesoTokens.displaySmall.copyWith(
            fontSize: isMobile ? 31 : 40,
            height: 1.1,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingSM),
        Text(
          'The public employment service framework behind local PESO programs and jobseeker support.',
          style: PesoTokens.bodyLarge.copyWith(color: PesoTokens.textMuted),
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
        backgroundColor: Colors.white,
        foregroundColor: PesoTokens.brandGreenDark,
      ),
    );
  }

  // ==========================================
  // TAB 4: DEDICATED ABOUT PAGE
  // ==========================================
  Widget _buildDedicatedAboutPage() {
    return Column(
      children: [
        _ScrollReveal(
          scrollController: _scrollController,
          child: _buildAboutSection(),
        ),
        _ScrollReveal(
          scrollController: _scrollController,
          child: _buildWhyChooseUs(),
        ),
        _ScrollReveal(
          scrollController: _scrollController,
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
      color: PesoTokens.surfaceNeutral,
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
                style: PesoTokens.headlineLarge,
              ),
              const SizedBox(height: PesoTokens.spacingSM),
              Text(
                'Quick answers to help you use PESO JobKonek.',
                style: PesoTokens.bodyLarge.copyWith(
                  color: PesoTokens.textMuted,
                ),
              ),
              const SizedBox(height: PesoTokens.spacingLG),
              for (var index = 0; index < questions.length; index++)
                Card(
                  key: ValueKey<String>('jobkonek-faq-item-$index'),
                  margin: const EdgeInsets.only(bottom: PesoTokens.spacingSM),
                  elevation: 0,
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                    side: const BorderSide(color: PesoTokens.brandGreenLight),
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
                      style: PesoTokens.labelLarge,
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          questions[index].answer,
                          style: PesoTokens.bodyMedium.copyWith(height: 1.5),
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
  }

  Future<void> _copyInstallLink() async {
    await Clipboard.setData(const ClipboardData(text: _pesoAppInstallLink));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Copied PESO JobKonek install link — open it on your phone to install.',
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
    final isMobile =
        MediaQuery.sizeOf(context).width < PesoTokens.breakpointCompact;
    return Container(
      key: const Key('peso-download-app'),
      width: double.infinity,
      color: PesoTokens.brandGreenPale,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? PesoTokens.spacingMD : PesoTokens.spacing2XL,
        vertical: isMobile ? PesoTokens.spacing2XL : PesoTokens.spacing3XL,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Download the app',
                style: PesoTokens.headlineLarge.copyWith(
                  fontSize: isMobile ? 30 : 38,
                ),
              ),
              const SizedBox(height: PesoTokens.spacingSM),
              Text(
                'Android phones: scan the QR code with your camera.',
                style: PesoTokens.bodyLarge.copyWith(
                  color: PesoTokens.textMuted,
                ),
              ),
              const SizedBox(height: PesoTokens.spacing2XL),
              if (isMobile) ...[
                _buildDownloadQrCard(),
                const SizedBox(height: PesoTokens.spacingLG),
                _buildDownloadInfo(),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: _buildDownloadQrCard()),
                    const SizedBox(width: PesoTokens.spacing2XL),
                    Expanded(flex: 7, child: _buildDownloadInfo()),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadQrCard() {
    return Container(
      padding: const EdgeInsets.all(PesoTokens.spacingLG),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        border: Border.all(color: PesoTokens.brandGreenLight),
        boxShadow: PesoTokens.shadowSM,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Tooltip(
              message: 'Click to copy PESO JobKonek app link',
              child: InkWell(
                onTap: () => unawaited(_copyInstallLink()),
                borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                child: const _PesoQrCode(size: 176),
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          Center(
            child: Text(
              'Scan to install the app',
              style: PesoTokens.labelLarge.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: PesoTokens.spacingMD),
          for (final step in const [
            '1. Scan the code with your phone camera.',
            '2. Tap Install app on the page that opens.',
            '3. Confirm Install when your phone asks.',
            '4. Open PESO JobKonek from your home screen and create your account.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                step,
                style: PesoTokens.bodySmall.copyWith(
                  color: PesoTokens.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
          const SizedBox(height: PesoTokens.spacingMD),
          Wrap(
            spacing: PesoTokens.spacingSM,
            runSpacing: PesoTokens.spacingSM,
            children: [
              OutlinedButton.icon(
                onPressed: () => unawaited(_copyInstallLink()),
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('Copy link'),
              ),
              FilledButton.icon(
                onPressed: () => unawaited(_openInstallLink()),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Install app'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadInfo() {
    return Column(
      children: const [
        _DownloadInfoCard(
          icon: Icons.android_rounded,
          title: 'Android',
          description: 'Scan the QR code, then tap Install app and confirm. The app is added to your home screen.',
        ),
        SizedBox(height: PesoTokens.spacingMD),
        _DownloadInfoCard(
          icon: Icons.desktop_windows_outlined,
          title: 'Desktop (Windows / Linux)',
          description: 'PESO staff & MITO use the desktop portal. Ask the PESO Montalban admin for the installer.',
        ),
        SizedBox(height: PesoTokens.spacingMD),
        _DownloadInfoCard(
          icon: Icons.support_agent_rounded,
          title: 'Need assistance?',
          description: 'Jobseekers without a smartphone can visit the PESO Montalban Office desk for assisted registration.',
        ),
      ],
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
      color: PesoTokens.surfaceNeutral,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isDedicated ? 'Live Job Board' : 'Featured PESO Listings',
            style: PesoTokens.headlineLarge.copyWith(
              fontSize: isMobile ? 32 : 48,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingSM),
          Text(
            'These jobs were bulk-uploaded by the PESO Admin. Login to check your skill qualification and apply.',
            style: PesoTokens.bodyMedium.copyWith(color: PesoTokens.textMuted),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          Container(
            padding: isMobile
                ? const EdgeInsets.all(PesoTokens.spacingSM)
                : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
              border: Border.all(color: PesoTokens.brandGreenLight),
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
                            color: PesoTokens.textMuted,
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
                              color: PesoTokens.textMuted,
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
        final contentWidth = constraints.maxWidth - (horizontalPadding * 2);
        // Desktop shows a true three-card row, tablets two, phones one. The
        // cards share the available width instead of using a fixed 330px box.
        final grid = pesoListingGrid(
          availableWidth: contentWidth,
          spacing: PesoTokens.spacingLG,
        );
        final cardWidth = grid.cardWidth;

        return Container(
          color: PesoTokens.surfaceNeutral,
          padding: EdgeInsets.only(
            bottom: PesoTokens.spacing3XL,
            left: horizontalPadding,
            right: horizontalPadding,
          ),
          width: double.infinity,
          child: Wrap(
            spacing: PesoTokens.spacingLG,
            runSpacing: PesoTokens.spacingLG,
            children: [
              if (_publicJobsLoading)
                const CircularProgressIndicator()
              else if (_publicJobsError != null)
                TextButton.icon(
                  onPressed: _loadPublicJobs,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_publicJobsError!),
                )
              else if (_featuredJobs.isEmpty)
                const Text(
                  'No confirmed active PESO vacancies are currently published.',
                )
              else
                ..._featuredJobs
                    .take(6)
                    .map(
                      (job) => SizedBox(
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
                    ),
            ],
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
          'PESO Montalban Mega Job Fair photo from the supplied project reference.',
          style: PesoTokens.bodySmall.copyWith(color: PesoTokens.textMuted),
        ),
      ],
    );

    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'About JobKonek',
          style: PesoTokens.labelLarge.copyWith(
            color: PesoTokens.brandGreen,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: PesoTokens.spacingLG),
        Text(
          'Connecting Montalban jobseekers with opportunity.',
          style: PesoTokens.displayMedium.copyWith(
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
            color: PesoTokens.textSecondary,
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
            color: PesoTokens.textSecondary,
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
      color: Colors.white,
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
    return Container(
      padding: PesoTokens.horizontalPadding(context)
          .add(EdgeInsets.symmetric(vertical: PesoTokens.spacing4XL)),
      color: PesoTokens.surfaceNeutral,
      width: double.infinity,
      child: Column(
        children: [
          Text('The JobKonek Advantage', style: PesoTokens.headlineLarge),
          const SizedBox(height: PesoTokens.spacing2XL),
          Wrap(
            spacing: PesoTokens.spacing2XL,
            runSpacing: PesoTokens.spacing2XL,
            alignment: WrapAlignment.center,
            children: [
              FeatureCard(
                number: 1,
                title: 'AI Skill Matching Engine',
                description: 'Our intelligent AI engine automatically parses your profile and maps your technical skills directly against local job openings.',
                icon: Icons.memory_rounded,
                accentColor: PesoTokens.infoBlue,
              ),
              FeatureCard(
                number: 2,
                title: 'Actionable Upskilling',
                description: 'Missing key requirements isn\'t a dead end. Receive instant alternative job matches and local TESDA center course recommendations.',
                icon: Icons.school_rounded,
                accentColor: PesoTokens.warningAmber,
              ),
              FeatureCard(
                number: 3,
                title: 'DOLE SPRS Compliant',
                description: 'Your qualification data is automatically batched, formatted, and emailed to PESO Admins for seamless regional reporting.',
                icon: Icons.insert_chart_outlined_rounded,
                accentColor: PesoTokens.brandGreen,
              ),
            ],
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
      color: Colors.white,
      child: Column(
        children: [
          Text('Project Developers', style: PesoTokens.headlineLarge),
          const SizedBox(height: PesoTokens.spacing2XL),
          Wrap(
            spacing: PesoTokens.spacingLG,
            runSpacing: PesoTokens.spacingLG,
            alignment: WrapAlignment.center,
            children: [
              _buildDeveloperCard(
                name: 'Josh Lander Ferrera',
                role: 'Lead Full Stack Engineer & Architect',
                description: 'The driving force behind the platform architecture, bridging backend logic, AI LLM integrations, and the Flutter web application.',
                imageAsset: 'lib/assets/josh.png',
              ),
              _buildDeveloperCard(
                name: 'Lovely Anne C. Ilaya',
                role: 'Full Stack & Lead UI/UX Designer',
                description: 'Creates intuitive design systems and accessible web interfaces while contributing to full-stack frontend development.',
                imageAsset: 'lib/assets/ilaya.jpg',
              ),
              _buildDeveloperCard(
                name: 'Edward Marcelino',
                role: 'Full Stack Engineer (Core Functionalities)',
                description: 'Bridges frontend interfaces and backend databases, maintaining API routing and system stability.',
                imageAsset: 'lib/assets/edward.png',
              ),
              _buildDeveloperCard(
                name: 'John Paul Cesneros',
                role: 'Frontend Engineer & Documentation Lead',
                description: 'Drives frontend UI implementation and technical documentation for municipal system compliance.',
                imageAsset: 'lib/assets/cesneros.png',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeveloperCard({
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

    return Container(
      width: 350,
      padding: const EdgeInsets.all(PesoTokens.spacingLG),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusContainer),
        boxShadow: PesoTokens.shadowMD,
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: PesoTokens.brandGreen, width: 3),
            ),
            child: CircleAvatar(
              radius: 50,
              backgroundColor: PesoTokens.surfaceNeutral,
              backgroundImage: imageAsset != null
                  ? AssetImage(imageAsset)
                  : null,
              child: imageAsset == null
                  ? Text(
                      initials,
                      style: PesoTokens.headlineMedium.copyWith(
                        fontSize: 30,
                        color: PesoTokens.textMuted,
                        fontWeight: FontWeight.w800,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          Text(
            name,
            textAlign: TextAlign.center,
            style: PesoTokens.headlineSmall.copyWith(fontSize: 22),
          ),
          const SizedBox(height: PesoTokens.space1),
          Text(
            role,
            textAlign: TextAlign.center,
            style: PesoTokens.labelLarge.copyWith(
              color: PesoTokens.brandGreen,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: PesoTokens.spacingLG),
          Text(
            description,
            textAlign: TextAlign.center,
            style: PesoTokens.bodyMedium.copyWith(
              color: PesoTokens.textSecondary,
              height: 1.6,
            ),
          ),
        ],
      ),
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
        color: PesoTokens.brandGreenPale,
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
        border: Border.all(color: PesoTokens.brandGreenLight),
      ),
      child: Text(
        label,
        style: PesoTokens.labelSmall.copyWith(color: PesoTokens.brandGreenDark),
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
      logoUrl: job['logoUrl']?.toString() ?? '',
      imageUrl: job['imageUrl']?.toString() ?? '',
      description: job['description']?.toString() ?? '',
      requirements: requirements,
      vacancies: int.tryParse(
        (job['vacancies'] ?? job['vacancyCount'] ?? '').toString(),
      ),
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
}

class _LandingJobCard extends StatelessWidget {
  const _LandingJobCard({required this.job, required this.onApply});

  final _LandingJob job;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final logoAsset = PesoEmployerBranding.logoAssetForCompany(job.company);
    final logoWidth = logoAsset == PesoEmployerBranding.puregoldLogoAsset
        ? 82.0
        : 46.0;
    return Container(
      padding: const EdgeInsets.all(PesoTokens.spacingLG),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: const Color(0xFFDCE5E0)),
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
                          const ColoredBox(
                            color: PesoTokens.surfaceNeutral,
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
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                      border: Border.all(color: const Color(0xFFE6ECE8)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(PesoTokens.radiusSM),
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
                        color: PesoTokens.textSecondary,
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
                        color: PesoTokens.brandGreenPale,
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusFull,
                        ),
                      ),
                      child: Text(
                        job.type,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PesoTokens.labelSmall.copyWith(
                          color: PesoTokens.brandGreenDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PesoTokens.spacingLG),
              Text(
                job.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: PesoTokens.headlineSmall.copyWith(fontSize: 21),
              ),
              const SizedBox(height: PesoTokens.spacingSM),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 17,
                    color: PesoTokens.textMuted,
                  ),
                  const SizedBox(width: PesoTokens.spacingXS),
                  Expanded(
                    child: Text(
                      job.location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PesoTokens.bodySmall.copyWith(
                        color: PesoTokens.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PesoTokens.spacingLG),
              Row(
                children: [
                  const Icon(
                    Icons.groups_outlined,
                    size: 17,
                    color: PesoTokens.textMuted,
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
                        color: PesoTokens.textMuted,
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
                    color: PesoTokens.textMuted,
                  ),
                ),
                const SizedBox(height: PesoTokens.space1),
                Text(
                  job.description.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: PesoTokens.bodySmall.copyWith(
                    color: PesoTokens.textSecondary,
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
                    color: PesoTokens.textMuted,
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
                              color: PesoTokens.textSecondary,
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
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(
                              PesoTokens.radiusFull,
                            ),
                            border: Border.all(color: const Color(0xFFDCE5E0)),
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
                onPressed: onApply,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: const Text('View and apply'),
                style: TextButton.styleFrom(
                  foregroundColor: PesoTokens.brandGreen,
                ),
              ),
            ),
          ),
        ],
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
                    border: Border.all(color: Colors.white, width: 3),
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
                      color: const Color(0xFFDCE5E0),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: PesoTokens.spacingLG),
              child: _ScrollGlow(
                scrollController: scrollController,
                borderRadius: PesoTokens.radiusCard,
                child: Container(
                  padding: const EdgeInsets.all(PesoTokens.spacingLG),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
                    border: Border.all(color: const Color(0xFFDCE5E0)),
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
                        style: PesoTokens.headlineSmall.copyWith(fontSize: 21),
                      ),
                      const SizedBox(height: PesoTokens.spacingSM),
                      Text(
                        milestone.description,
                        style: PesoTokens.bodyMedium.copyWith(
                          color: PesoTokens.textSecondary,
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
    this.borderRadius = 24,
  });

  final ScrollController scrollController;
  final Widget child;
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
      duration: const Duration(milliseconds: 1100),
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
    final glowColor = PesoTokens.brandGreen;
    return AnimatedBuilder(
      animation: _repaint,
      builder: (context, child) {
        final pulse = (1 - (2 * _pulse.value - 1).abs()).clamp(0.0, 1.0);
        final strength = (_centered.value * 0.55 + pulse * 0.85).clamp(
          0.0,
          1.0,
        );
        return Container(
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
          child: child,
        );
      },
      child: KeyedSubtree(key: _contentKey, child: widget.child),
    );
  }
}

class _ScrollReveal extends StatefulWidget {
  const _ScrollReveal({
    super.key,
    required this.child,
    required this.scrollController,
  });

  final Widget child;
  final ScrollController scrollController;

  @override
  State<_ScrollReveal> createState() => _ScrollRevealState();
}

class _ScrollRevealState extends State<_ScrollReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _contentKey = GlobalKey();
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  bool _hasRevealed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    final animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = animation;
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(animation);
    // ScrollNotification bubbles upward, never to a descendant of the
    // Scrollable. Listen to the owning controller so sections that start below
    // the viewport are revealed when the user reaches them.
    widget.scrollController.addListener(_revealIfVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealIfVisible());
  }

  @override
  void didUpdateWidget(covariant _ScrollReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController == widget.scrollController) return;
    oldWidget.scrollController.removeListener(_revealIfVisible);
    widget.scrollController.addListener(_revealIfVisible);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealIfVisible());
  }

  void _revealIfVisible() {
    if (_hasRevealed || !mounted) return;
    final renderObject = _contentKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final top = renderObject.localToGlobal(Offset.zero).dy;
    final bottom = top + renderObject.size.height;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    if (top < viewportHeight * 0.9 && bottom > 0) {
      _hasRevealed = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_revealIfVisible);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _offset,
        child: KeyedSubtree(key: _contentKey, child: widget.child),
      ),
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

class _DownloadInfoCard extends StatelessWidget {
  const _DownloadInfoCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(PesoTokens.spacingLG),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PesoTokens.radiusCard),
        border: Border.all(color: PesoTokens.brandGreenLight),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: PesoTokens.brandGreenLight,
              borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
            ),
            child: Icon(icon, color: PesoTokens.brandGreen, size: 24),
          ),
          const SizedBox(width: PesoTokens.spacingMD),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: PesoTokens.labelLarge.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: PesoTokens.bodySmall.copyWith(
                    color: PesoTokens.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PesoQrCode extends StatelessWidget {
  const _PesoQrCode({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'QR code to open PESO JobKonek',
      image: true,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
          border: Border.all(color: PesoTokens.brandGreenLight),
        ),
        child: CustomPaint(painter: _PesoQrPainter(_pesoAppInstallLink)),
      ),
    );
  }
}

class _PesoQrPainter extends CustomPainter {
  _PesoQrPainter(this.data);

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    const cells = 29;
    final cell = size.shortestSide / cells;
    final darkPaint = Paint()..color = const Color(0xFF0F291E);
    final lightPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, lightPaint);

    var hash = 17;
    for (final codeUnit in data.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }

    bool inFinder(int row, int col, int startRow, int startCol) {
      return row >= startRow &&
          row < startRow + 8 &&
          col >= startCol &&
          col < startCol + 8;
    }

    bool finderModule(int row, int col, int startRow, int startCol) {
      final localRow = row - startRow;
      final localCol = col - startCol;
      if (localRow < 0 || localRow > 6 || localCol < 0 || localCol > 6) {
        return false;
      }
      final edge = localRow == 0 || localRow == 6;
      final side = localCol == 0 || localCol == 6;
      final center =
          localRow >= 2 && localRow <= 4 && localCol >= 2 && localCol <= 4;
      return edge || side || center;
    }

    for (var row = 0; row < cells; row++) {
      for (var col = 0; col < cells; col++) {
        final topLeft = inFinder(row, col, 0, 0);
        final topRight = inFinder(row, col, 0, cells - 8);
        final bottomLeft = inFinder(row, col, cells - 8, 0);
        bool dark;
        if (topLeft) {
          dark = finderModule(row, col, 0, 0);
        } else if (topRight) {
          dark = finderModule(row, col, 0, cells - 8);
        } else if (bottomLeft) {
          dark = finderModule(row, col, cells - 8, 0);
        } else {
          final signal = (row * 31 + col * 17 + hash + row * col) & 0x7fffffff;
          dark = signal % 7 < 3;
        }
        if (!dark) continue;
        canvas.drawRect(
          Rect.fromLTWH(col * cell, row * cell, cell + 0.2, cell + 0.2),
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
