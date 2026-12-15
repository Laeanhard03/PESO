import 'dart:async';

import '../Reusable_Designs/peso_loading_line.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../peso_services/app_toast.dart';

import '../../peso_services/auth_service.dart';
import '../../peso_services/peso_role_policy.dart';
import '../../peso_services/onboarding_prompt_lifecycle.dart';
import '../../peso_logic/peso_ai_engine.dart';
import '../../peso_logic/onboarding_ai_evidence.dart';
import '../../peso_logic/job_interest_recommendations.dart';
import '../../peso_logic/historical_job_openings.dart';
import '../../peso_logic/qualification_decision.dart';
import '../../peso_logic/resume_autofill.dart';
import '../../peso_logic/required_nsrp_flow.dart';
import '../../peso_models/profile_artifact.dart';
import '../../peso_services/profile_artifact_service.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/presence_heartbeat.dart';
import '../../peso_services/last_tab_memory.dart';
import '../../peso_services/applicant_draft_service.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../peso_models/job_posting.dart';
import '../../peso_models/peso_desk.dart';
import '../Reusable_Designs/peso_images.dart';
import '../Reusable_Designs/resume_ai_autofill.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_theme.dart';
import '../Reusable_Designs/theme_preferences.dart';
import '../Reusable_Designs/pesoform_ui.dart';
import '../Reusable_Designs/resumebuilder_ui.dart';

// Tab File Imports
import 'user_job_feed_tab.dart';
import 'user_ai_profile_tab.dart';
import 'user_vacancies_tab.dart';
import 'user_outcomes_tab.dart';
import 'peso_submission_sheet.dart';
import 'user_notifications_sheet.dart';
import 'required_setup_dialog.dart';
import '../Login_register_pages/privacy_notice.dart';
import '../Reusable_Designs/spotlight_tour.dart';
import 'user_settings_tab.dart';
import 'user_account_tab.dart';
import 'user_profile_avatar.dart';
import 'job_readiness_dialog.dart';
import 'job_readiness_model.dart';
import 'job_evaluation_result_dialog.dart';
import 'notice_role_comparison_dialog.dart';
import 'readiness_report_card.dart';
import 'user_qualifications_editor.dart';
import '../Login_register_pages/signed_out_home.dart';

class UserProfile extends StatefulWidget {
  final Map<String, dynamic>? aiProfileData;
  final bool newRegistration;

  final Map<String, dynamic> initialResumeData;
  final Map<String, dynamic> initialPesoFormData;
  final String? initialOnboardingText;
  final List<ProfileArtifactInput> retryArtifacts;
  final bool aiExtractionUnavailable;
  final bool onboardingSourcesSaved;
  final VoidCallback? onSwitchToAdmin;

  const UserProfile({
    super.key,
    this.aiProfileData,
    this.newRegistration = false,
    this.initialResumeData = const {},
    this.initialPesoFormData = const {},
    this.initialOnboardingText,
    this.retryArtifacts = const [],
    this.aiExtractionUnavailable = false,
    this.onboardingSourcesSaved = true,
    this.onSwitchToAdmin,
  });

  @override
  State<UserProfile> createState() => _UserProfileState();
}

class _UserProfileState extends State<UserProfile> {
  bool get _isAdministrator =>
      normalizePesoRole(_accountProfile['role']) == 'admin';

  final GlobalKey<SpotlightTourState> _tourKey =
      GlobalKey<SpotlightTourState>();
  final GlobalKey _tourFeedKey = GlobalKey(debugLabel: 'jobseeker-feed-tab');
  final GlobalKey _tourProfileKey = GlobalKey(debugLabel: 'jobseeker-ai-tab');
  final GlobalKey _tourOutcomesKey = GlobalKey(
    debugLabel: 'jobseeker-outcomes-tab',
  );
  final GlobalKey _tourVacanciesKey = GlobalKey(
    debugLabel: 'jobseeker-vacancies-tab',
  );
  final GlobalKey _tourSettingsKey = GlobalKey(
    debugLabel: 'jobseeker-settings-tab',
  );

  GlobalKey? _tourTabKey(int index) => switch (index) {
    0 => _tourFeedKey,
    1 => _tourProfileKey,
    2 => _tourOutcomesKey,
    3 => _tourSettingsKey,
    5 => _tourVacanciesKey,
    _ => null,
  };
  int _selectedIndexValue = 0;
  bool _tabChosenThisVisit = false;
  int get _selectedIndex => _selectedIndexValue;

  /// Every tab change is remembered so a refresh or a new browser tab opens
  /// the same page as the original tab.
  set _selectedIndex(int value) {
    _selectedIndexValue = value;
    _tabChosenThisVisit = true;
    unawaited(LastTabMemory.save('user', _currentUidOrNull(), '$value'));
  }

  String? _currentUidOrNull() {
    try {
      return Firebase.apps.isNotEmpty
          ? FirebaseAuth.instance.currentUser?.uid
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _restoreLastTab() async {
    final saved = int.tryParse(
      await LastTabMemory.read('user', _currentUidOrNull()) ?? '',
    );
    if (!mounted || _tabChosenThisVisit || saved == null) return;
    if (saved < 0 || saved > 5 || saved == _selectedIndexValue) return;
    setState(() => _selectedIndexValue = saved);
  }

  String? _submittingReportId;
  bool _isLoggingOut = false;
  String _selectedLanguage = 'English';
  bool _languageChosenInThisSession = false;
  bool _emailNotifications = true;
  bool _appNotifications = true;
  bool _shareNsrpProfile = false;
  bool _aiUnavailable = false;
  bool _retryingAi = false;
  bool _regeneratingNsrp = false;
  // True while the resume builder or NSRP form page is open, so a double tap
  // on "Create resume" / "Edit NSRP" cannot open the same page twice.
  bool _workspaceOpen = false;
  // True while a picked resume/PDF uploads, so it cannot be sent twice.
  bool _uploadingDocument = false;
  // The applicant declined resume processing (RA 10173 consent):
  // leave the resume out of later profile extraction too.
  bool _resumeReadingDeclined = false;
  bool _resumeProcessingConsentGranted = false;
  Map<String, dynamic> _accountProfile = <String, dynamic>{};
  Map<String, dynamic> _accountDocuments = <String, dynamic>{};
  bool _onboardingModalShown = false;
  bool _welcomeFinished = true;
  String? _dashboardSessionUid;
  StreamSubscription<User?>? _authStateSubscription;
  final OnboardingDialogHandle<String> _onboardingDialog =
      OnboardingDialogHandle<String>();

  // A mounted Flutter State can outlive an authentication change. Missing
  // document reminders belong only to the exact active Firebase applicant.
  bool _sameSignedInApplicant(String? uid) {
    final currentUid = Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    return uid == _dashboardSessionUid &&
        OnboardingPromptGuard.sameApplicant(
          mounted: mounted,
          loggingOut: _isLoggingOut,
          dashboardUid: _dashboardSessionUid,
          currentUid: currentUid,
        );
  }

  void _dismissRequiredOnboarding() => _onboardingDialog.dismiss();

  Uint8List? _profilePhotoBytes;
  String? _loadedPhotoId;
  Map<String, dynamic> _aiProfileData = <String, dynamic>{};
  Map<String, dynamic> _resumeData = <String, dynamic>{};
  Map<String, dynamic> _pesoFormData = <String, dynamic>{};
  List<Map<String, dynamic>> _profileArtifacts = <Map<String, dynamic>>[];
  ProfileArtifactInput? _pendingResumeExtraction;
  String _selectedJobCategory = PesoJobCategories.all;
  String _selectedJobCompany = '';
  final TextEditingController _jobSearchController = TextEditingController();
  String _jobSearchQuery = '';
  final Map<String, Map<String, dynamic>> _jobTranslationCache = {};
  final Set<String> _translationPending = {};
  final Set<String> _translationErrors = {};
  Timer? _jobExpiryTimer;
  Timer? _jobSearchDebounce;
  int _jobRequestGeneration = 0;
  int _expiryRefreshTicks = 0;
  String? _nextJobPageToken;
  bool _loadingMoreJobs = false;
  List<Map<String, dynamic>> _pesoEvents = [];
  bool _eventsLoading = true;
  String? _eventsLoadError;

  // Controllers for the extracted profile details tab.
  late final TextEditingController _nameController;
  late final TextEditingController _titleController;
  late final TextEditingController _bioController;

  // Extracted profile details.
  List<String> _userSkills = [];
  String _userName = 'Job Seeker';
  String _userTitle = 'Professional';

  // --- JOB FEED DATA ---
  final List<Map<String, dynamic>> _availableJobs = <Map<String, dynamic>>[];
  bool _jobsLoading = true;
  String? _jobLoadError;
  bool _refreshingCareerRecommendations = false;
  DateTime? _lastCareerRecommendationAttempt;
  // Report whose MRQ appeal is being saved (one at a time).
  String? _appealReportId;
  Map<String, dynamic>? _careerRecommendations;
  bool _careerRecommendationsStale = false;

  Map<String, dynamic>? _selectedJob;
  bool _hasManuallySelectedJob = false;
  final List<Map<String, dynamic>> _assessmentOutcomes = [];
  List<Map<String, dynamic>> _myApplications = const [];
  bool _applicationsLoading = true;
  String? _applicationsError;
  int _unreadNotifications = 0;
  final PresenceHeartbeat _presence = PresenceHeartbeat();
  String? _focusedApplicationId;

  final Color _primary = const Color(0xFF006D37);
  final Color _textDark = const Color(0xFF0F2A1E);
  final Color _textLight = const Color(0xFF4A5E54);

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null) {
      _presence.start();
    }
    if (Firebase.apps.isNotEmpty) {
      _dashboardSessionUid = FirebaseAuth.instance.currentUser?.uid;
      _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen((
        user,
      ) {
        if (!mounted) return;
        if (user == null || user.uid != _dashboardSessionUid) {
          _dismissRequiredOnboarding();
        }
      });
    }
    _initializeAIProfileData();
    _resumeData = Map<String, dynamic>.from(widget.initialResumeData);
    _pesoFormData = Map<String, dynamic>.from(widget.initialPesoFormData);
    _aiUnavailable = widget.aiExtractionUnavailable;
    if (_aiUnavailable) {
      _userTitle = '';
      _userSkills = [];
      _titleController.clear();
      _bioController.clear();
      _nameController.clear();
    }
    _loadAccountProfile();
    _loadJobPostings();
    _loadMyApplications();
    unawaited(_loadPublicEvents());
    // Walk-in & LRA Desk details edited by IT Admin.
    unawaited(PesoDeskStore.load());
    _welcomeFinished = !widget.newRegistration;
    if (!widget.newRegistration) unawaited(_restoreLastTab());
    if (widget.newRegistration) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _welcomeNewApplicant();
        _welcomeFinished = true;
        if (mounted) unawaited(_showRequiredOnboarding());
      });
    }
    _jobExpiryTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      final visible = _filteredAvailableJobs();
      setState(() {
        if (_selectedJob != null && !visible.contains(_selectedJob)) {
          _selectedJob = visible.isEmpty ? null : visible.first;
        }
      });
      // Reconcile deletes and newly published jobs without excessive polling.
      _expiryRefreshTicks++;
      if (_expiryRefreshTicks % 2 == 0 && !_jobsLoading && !_loadingMoreJobs) {
        unawaited(_loadJobPostings());
        unawaited(_loadMyApplications());
      }
    });
  }

  Future<void> _logoutAndReturnToLanding() async {
    if (_isLoggingOut || !mounted) return;
    setState(() => _isLoggingOut = true);
    // Pending profile requests and dialogs must stop at the logout boundary.
    _dismissRequiredOnboarding();
    try {
      await AuthService.signOut();
    } catch (_) {
      if (mounted) {
        setState(() => _isLoggingOut = false);
        AppToast.error(
          context,
          'Could not sign out. Check your connection and retry.',
        );
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => signedOutHome()),
      (_) => false,
    );
  }

  Future<void> _welcomeNewApplicant() async {
    if (!mounted) return;
    final chosen = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
        title: const Row(
          children: [
            Icon(Icons.celebration_rounded, color: Color(0xFF006D37)),
            SizedBox(width: 10),
            Expanded(child: Text('Welcome to PESO JobKonek!')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your registration is complete. Which language would you prefer for your job-search workspace?',
              ),
              const SizedBox(height: 8),
              const Text(
                'English is the default. You can switch anytime in Settings > System Language. Original employer requirements remain available in English.',
                style: TextStyle(fontSize: 12, color: Color(0xFF4A5E54)),
              ),
              const SizedBox(height: 14),
              for (final lang in const ['English', 'Tagalog', 'Taglish'])
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    lang == 'English' ? Icons.language : Icons.translate,
                    color: const Color(0xFF006D37),
                  ),
                  title: Text(
                    lang,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: lang == 'Taglish'
                      ? const Text('Mixed English / Filipino')
                      : null,
                  onTap: () => Navigator.of(dialogContext).pop(lang),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (chosen != null) {
      setState(() {
        _selectedLanguage = chosen;
        _languageChosenInThisSession = true;
      });
      await _persistPreferences();
      unawaited(_translateSelectedJob());
    }
  }

  String get _preferredOccupation {
    final preferences = <String>{};
    for (final source in [_pesoFormData, _resumeData]) {
      final essentials = source['applicantEssentials'];
      if (essentials is Map) {
        final desired =
            essentials['preferredOccupation']?.toString().trim() ?? '';
        if (desired.isNotEmpty) preferences.add(desired);
      }
      final entries = source['entries'];
      if (entries is List) {
        for (final item in entries.whereType<Map>()) {
          final label = item['label']?.toString() ?? '';
          if (RegExp(
            r'preferred occupation|desired (job|position)|job preference',
            caseSensitive: false,
          ).hasMatch(label)) {
            final desired = item['value']?.toString().trim() ?? '';
            if (desired.isNotEmpty) preferences.add(desired);
          }
        }
      }
    }
    return preferences.join(', ');
  }

  List<String> get _sourceSupportedSkills {
    final terms = <String>[];
    final extracted = _accountProfile['aiMatchingExtraction'];
    if (extracted is Map) {
      for (final key in [
        'skills',
        'certifications',
        'education',
        'occupationCategories',
      ]) {
        final facts = extracted[key];
        if (facts is List) {
          for (final fact in facts) {
            final term = fact is Map
                ? fact['field']?.toString() ?? ''
                : fact.toString();
            if (term.isNotEmpty) terms.add(term);
          }
        }
      }
    }
    for (final form in [_pesoFormData, _resumeData]) {
      final essentials = form['applicantEssentials'];
      if (essentials is Map &&
          essentials['skillsStage'] == 'Has skills or training to list') {
        terms.add(essentials['skills']?.toString() ?? '');
      }
      for (final fieldKey in ['entries', 'fields']) {
        final fields = form[fieldKey];
        if (fields is! List) continue;
        for (final field in fields.whereType<Map>()) {
          final label = [
            field['section'],
            field['label'],
          ].whereType<String>().join(' ');
          if (RegExp(
                r'skill|training|certificat|occupation|work experience|employment history|course|qualification',
                caseSensitive: false,
              ).hasMatch(label) &&
              !RegExp(
                r'name|birth|gender|sex|phone|email|address|religion|civil status',
                caseSensitive: false,
              ).hasMatch(label)) {
            terms.add(field['value']?.toString() ?? '');
          }
        }
      }
    }
    return terms
        .expand((term) => term.split(RegExp(r'[,;\n]+')))
        .map((term) => term.trim())
        .where((term) => term.length >= 3 && term.length <= 90)
        .toSet()
        .take(60)
        .toList();
  }

  List<Map<String, dynamic>> _filteredAvailableJobs([
    String? category,
    String? company,
  ]) {
    final selectedCategory = category ?? _selectedJobCategory;
    final selectedCompany = company ?? _selectedJobCompany;
    final query = _jobSearchQuery.trim().toLowerCase();
    const filipinoRoleNames = <String, String>{
      'karpintero': 'carpenter',
      'manghihinang': 'welder',
      'drayber': 'driver',
      'tsuper': 'driver',
      'kahera': 'cashier',
      'kusinero': 'cook',
      'tagalinis': 'cleaner',
      'guro': 'teacher',
      'bantay': 'guard',
      'konstruksyon': 'construction',
      'opisina': 'office',
      'panadero': 'baker',
      'trabaho': 'job',
    };
    final translatedQuery = query
        .split(RegExp(r'\s+'))
        .map((word) => filipinoRoleNames[word] ?? word)
        .join(' ');
    final filtered = _availableJobs
        .where(PesoJobCategories.isVisible)
        // Search always respects the selected posting category.
        .where(
          (job) =>
              selectedCategory == PesoJobCategories.all ||
              job['category']?.toString() == selectedCategory,
        )
        .where((job) {
          if (selectedCompany.isEmpty) return true;
          return (job['company']?.toString().trim() ?? '').toLowerCase() ==
              selectedCompany.trim().toLowerCase();
        })
        .where((job) {
          if (query.isEmpty) return true;
          final cached =
              _jobTranslationCache['${job['id']}|$_selectedLanguage'];
          return [
                'title',
                'company',
                'location',
                'description',
                'type',
                'category',
              ].any((field) {
                final raw = (job[field]?.toString() ?? '').toLowerCase();
                return raw.contains(query) || raw.contains(translatedQuery);
              }) ||
              (cached?['title']?.toString().toLowerCase().contains(query) ??
                  false) ||
              (cached?['description']?.toString().toLowerCase().contains(
                    query,
                  ) ??
                  false);
        })
        .toList();
    if (query.isNotEmpty) return filtered;
    if (filtered.any((job) => job['isHistoricalListing'] == true)) {
      return filtered;
    }
    final goMatching =
        _careerRecommendations ?? _accountProfile['latestAiJobMatch'];
    return rankJobOpportunities(
      filtered,
      preferredOccupations: _preferredOccupation,
      sourceSupportedSkills: _sourceSupportedSkills,
      goMatching: goMatching is Map
          ? Map<String, dynamic>.from(goMatching)
          : null,
    );
  }

  Future<void> _translateSelectedJob({bool forceRetry = false}) async {
    final selected = _selectedJob;
    final language = _selectedLanguage;
    if (!mounted ||
        selected == null ||
        selected['isHistoricalListing'] == true ||
        language == 'English') {
      return;
    }
    final jobId = selected['id']?.toString() ?? '';
    if (jobId.isEmpty) return;
    final key = '$jobId|$language';
    if (_translationPending.contains(key) ||
        (!forceRetry &&
            (_jobTranslationCache.containsKey(key) ||
                _translationErrors.contains(key)))) {
      return;
    }
    setState(() {
      _translationPending.add(key);
      _translationErrors.remove(key);
    });
    try {
      final response = await PesoApiClient.translateJob(
        jobId: jobId,
        language: language,
      );
      final translation = response['translation'];
      if (translation is! Map) {
        throw const FormatException('Translation missing');
      }
      if (!mounted) return;
      setState(
        () =>
            _jobTranslationCache[key] = Map<String, dynamic>.from(translation),
      );
    } catch (_) {
      if (mounted) setState(() => _translationErrors.add(key));
    } finally {
      if (mounted) setState(() => _translationPending.remove(key));
    }
  }

  Map<String, dynamic> _jobPostingForFeed(Map<String, dynamic> job) {
    final requirements = job['requirements'];
    final rawMatch = job['matchScore'] ?? job['match'];
    final isHistoricalListing = job['isHistoricalListing'] == true;
    final imageUrl =
        (job['imageUrl'] ?? job['image'] ?? job['bannerUrl'] ?? job['photoUrl'])
            ?.toString() ??
        '';
    final rawDescription = job['description']?.toString() ?? '';
    final sourceMarker = RegExp(
      r'^\[PESO_PUBLIC_PDF_LISTING\|title=([^|]+)\|url=([^|]+)\|pages=(\d+)-(\d+)\]\s*',
    ).firstMatch(rawDescription);
    final isPublicPdfListing =
        job['isPublicPdfListing'] == true || sourceMarker != null;
    final sourcePageStart =
        int.tryParse(job['sourcePageStart']?.toString() ?? '') ??
        int.tryParse(sourceMarker?.group(3) ?? '') ??
        1;
    final sourcePageEnd =
        int.tryParse(job['sourcePageEnd']?.toString() ?? '') ??
        int.tryParse(sourceMarker?.group(4) ?? '') ??
        sourcePageStart;
    return <String, dynamic>{
      ...job,
      '_persistedPosting': !isHistoricalListing,
      'id': job['id']?.toString() ?? '',
      'title': job['title']?.toString() ?? 'Untitled job',
      'company': job['company']?.toString() ?? 'Employer',
      'location': job['location']?.toString() ?? 'Location not provided',
      'salary': isHistoricalListing
          ? ''
          : job['salary']?.toString() ?? 'Salary not provided',
      'type':
          job['employmentType']?.toString() ??
          job['type']?.toString() ??
          'Not specified',
      'vacancies':
          job['listingLabel']?.toString() ??
          (isPublicPdfListing && job['aiListingKind'] == 'notice'
              ? 'Multiple roles'
              : isHistoricalListing
              ? (job['vacancies'] ?? job['vacancyCount'] ?? 'Not specified')
                    .toString()
              : (job['vacancies'] ?? 'Not specified').toString()),
      'match': rawMatch is num ? rawMatch.toInt() : 0,
      'image': imageUrl.trim(),
      'imageFallback': PesoImageAssets.jobFallbackFor(job),
      'isPublicPdfListing': isPublicPdfListing,
      'listingLabel':
          job['listingLabel']?.toString() ??
          (isPublicPdfListing && job['aiListingKind'] == 'notice'
              ? 'Multiple roles'
              : ''),
      'sourceTitle':
          job['sourceTitle']?.toString() ?? sourceMarker?.group(1) ?? '',
      'sourceUrl': job['sourceUrl']?.toString() ?? sourceMarker?.group(2) ?? '',
      'sourcePageStart': sourcePageStart,
      'sourcePageEnd': sourcePageEnd,
      'availabilityNote':
          job['availabilityNote']?.toString() ??
          (isPublicPdfListing
              ? 'The PDF does not confirm whether these openings are still available. Contact PESO Montalban before applying.'
              : ''),
      'description': sourceMarker == null
          ? rawDescription
          : rawDescription.substring(sourceMarker.end).trim(),
      'reqs': requirements is List
          ? requirements.map((item) => item.toString()).toList()
          : <String>[],
    };
  }

  List<Map<String, dynamic>> _linkedRolesForSelectedNotice() {
    final notice = _selectedJob;
    if (notice == null || notice['aiListingKind'] != 'notice') return [];
    final embedded = notice['linkedRoles'];
    if (embedded is List) {
      return embedded
          .whereType<Map>()
          .map((row) => _jobPostingForFeed(Map<String, dynamic>.from(row)))
          .where(PesoJobCategories.isVisible)
          .toList();
    }
    final rawIds = notice['linkedRoleIds'];
    if (rawIds is! List) return [];
    final visibleById = <String, Map<String, dynamic>>{
      for (final job in _availableJobs.where(PesoJobCategories.isVisible))
        if (job['aiListingKind'] == 'role' &&
            job['id']?.toString().isNotEmpty == true)
          job['id'].toString(): job,
    };
    return rawIds
        .map((id) => visibleById[id.toString()])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  String get _serverJobSearch {
    const translated = <String, String>{
      'karpintero': 'carpenter',
      'manghihinang': 'welder',
      'drayber': 'driver',
      'tsuper': 'driver',
      'kahera': 'cashier',
      'kusinero': 'cook',
      'tagalinis': 'cleaner',
      'guro': 'teacher',
      'bantay': 'guard',
      'konstruksyon': 'construction',
      'opisina': 'office',
      'panadero': 'baker',
      'trabaho': 'job',
    };
    return _jobSearchQuery
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((word) => translated[word] ?? word)
        .join(' ');
  }

  void _scheduleJobSearch() {
    _jobSearchDebounce?.cancel();
    _jobSearchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_loadJobPostings()),
    );
  }

  Future<void> _loadJobPostings() async {
    final generation = ++_jobRequestGeneration;
    if (mounted) {
      setState(() {
        _jobsLoading = true;
        _jobLoadError = null;
      });
    }
    try {
      final result = await PesoApiClient.listJobsPage(
        limit: 100,
        search: _serverJobSearch,
        category: _selectedJobCategory,
      );
      final rows = result['jobs'];
      if (rows is! List) {
        throw const FormatException('Invalid PESO job response');
      }
      final publishedPostings = rows
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final displayPostings = await jobListingsForDisplay(
        publishedJobs: publishedPostings,
        allowHistoricalFallback:
            kDebugMode &&
            (_selectedJobCategory == PesoJobCategories.all ||
                _selectedJobCategory == PesoJobCategories.walkInApplication),
      );
      final postings = displayPostings
          .where(PesoJobCategories.isVisible)
          .map(_jobPostingForFeed)
          .toList();
      if (!mounted || generation != _jobRequestGeneration) return;
      setState(() {
        _jobsLoading = false;
        _jobLoadError = null;
        _nextJobPageToken = result['nextPageToken']?.toString();
        _availableJobs
          ..clear()
          ..addAll(postings);
        final visible = _filteredAvailableJobs();
        final selectedId = _selectedJob?['id']?.toString();
        final retained = visible.where(
          (job) => job['id']?.toString() == selectedId,
        );
        if (!_hasManuallySelectedJob || retained.isEmpty) {
          _selectedJob = visible.isEmpty ? null : visible.first;
          _hasManuallySelectedJob = false;
        } else {
          _selectedJob = retained.first;
        }
      });
      unawaited(_translateSelectedJob());
      unawaited(_refreshCareerRecommendations());
    } catch (error) {
      if (!mounted || generation != _jobRequestGeneration) return;
      debugPrint('[JOBS] API unavailable (${error.runtimeType}).');
      setState(() {
        _jobsLoading = false;
        _jobLoadError =
            error is PesoApiException &&
                (error.code == 'unauthenticated' ||
                    error.code == 'invalid_or_expired_token')
            ? 'Your session expired. Sign in again, then reload the job feed.'
            : 'Could not load PESO job openings. Existing listings were not deleted; retry.';
      });
    }
  }

  Future<void> _loadMoreJobPostings() async {
    final token = _nextJobPageToken;
    if (_loadingMoreJobs || _jobsLoading || token == null) return;
    final generation = _jobRequestGeneration;
    setState(() => _loadingMoreJobs = true);
    try {
      final result = await PesoApiClient.listJobsPage(
        limit: 60,
        pageToken: token,
        search: _serverJobSearch,
        category: _selectedJobCategory,
      );
      final rows = result['jobs'];
      if (rows is! List) {
        throw const FormatException('Invalid PESO job response');
      }
      if (!mounted || generation != _jobRequestGeneration) return;
      final existing = _availableJobs
          .map((job) => job['id']?.toString())
          .toSet();
      final additions = rows
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where(PesoJobCategories.isVisible)
          .map(_jobPostingForFeed)
          .where((job) => existing.add(job['id']?.toString()))
          .toList();
      setState(() {
        _availableJobs.addAll(additions);
        _nextJobPageToken = result['nextPageToken']?.toString();
        _jobLoadError = null;
      });
    } catch (error) {
      if (mounted && generation == _jobRequestGeneration) {
        setState(
          () => _jobLoadError = 'More PESO jobs could not be loaded. Retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMoreJobs = false);
    }
  }

  Future<void> _loadMyApplications() async {
    if (!mounted) return;
    unawaited(_refreshNotificationCount());
    setState(() {
      _applicationsLoading = true;
      _applicationsError = null;
    });
    try {
      final all = <Map<String, dynamic>>[];
      String? pageToken;
      do {
        final result = await PesoApiClient.listMyApplications(
          limit: 100,
          pageToken: pageToken,
        );
        final rows = result['applications'];
        if (rows is! List) {
          throw const FormatException('Invalid application history');
        }
        all.addAll(
          rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)),
        );
        pageToken = result['nextPageToken']?.toString();
      } while (pageToken != null && pageToken.isNotEmpty && all.length < 500);
      if (!mounted) return;
      setState(() {
        _myApplications = all;
        _applicationsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applicationsLoading = false;
        _applicationsError = 'Could not refresh application statuses.';
      });
    }
  }

  /// Unread count for the bell badge. Best effort: a failure keeps the old count.
  Future<void> _refreshNotificationCount() async {
    try {
      final result = await PesoApiClient.getNotifications(limit: 30);
      if (!mounted) return;
      setState(
        () => _unreadNotifications =
            (result['unreadCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {}
  }

  Widget _notificationIcon(IconData icon, {double? size}) => Badge(
    key: const Key('user-notification-badge'),
    isLabelVisible: _unreadNotifications > 0,
    label: Text(_unreadNotifications > 99 ? '99+' : '$_unreadNotifications'),
    child: Icon(icon, size: size),
  );

  Future<void> _openNotifications() async {
    List<Map<String, dynamic>> notices;
    try {
      final result = await PesoApiClient.getNotifications();
      final rows = result['notifications'];
      notices = rows is List
          ? rows
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
      _unreadNotifications = (result['unreadCount'] as num?)?.toInt() ?? 0;
    } catch (_) {
      if (!mounted) return;
      AppToast.warning(
        context,
        'Could not load notifications. Check your connection and retry.',
      );
      return;
    }
    if (!mounted) return;
    setState(() {});
    void goTo(Map<String, dynamic>? notice) {
      if (!mounted) return;
      setState(() {
        if (notice?['target'] == 'account') {
          _selectedIndex = 4;
        } else if (notice?['target'] == 'settings') {
          // Concern replies live in Settings → Help & Concerns.
          _selectedIndex = 3;
        } else {
          _focusedApplicationId = notice?['applicationId']?.toString();
          _selectedIndex = 2;
        }
      });
      final target = notice?['target'];
      if (target != 'account' && target != 'settings') {
        unawaited(_loadMyApplications());
      }
    }

    Future<void> markAllRead() async {
      try {
        await PesoApiClient.markNotificationsSeen();
        if (mounted) setState(() => _unreadNotifications = 0);
      } catch (_) {}
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
            maxWidth: 640,
          ),
          child: StatefulBuilder(
            builder: (sheetContext, setSheet) => UserNotificationsSheet(
              notifications: notices,
              onMarkAllRead: () async {
                await markAllRead();
                setSheet(() {
                  notices = [
                    for (final n in notices) {...n, 'read': true},
                  ];
                });
              },
              onOpen: (notice) {
                Navigator.pop(sheetContext);
                goTo(notice);
              },
              onViewAll: () {
                Navigator.pop(sheetContext);
                goTo(null);
              },
            ),
          ),
        ),
      ),
    );
    // Opening the list counts as seeing it.
    if (_unreadNotifications > 0) unawaited(markAllRead());
  }

  /// Refresh recommendations against all saved, active job postings after both
  /// profile and job feed have loaded. This uses only saved source evidence
  /// and the existing Go Mini-AI endpoint; no unverified Gemini claims or MRQ.
  Future<void> _refreshCareerRecommendations() async {
    if (_refreshingCareerRecommendations) {
      // A check against the older form is still running: run again after it
      // so the Match feed follows the latest saved NSRP Form and resume.
      _careerRecommendationsStale = true;
      return;
    }
    if (!mounted ||
        _availableJobs.isEmpty ||
        _availableJobs.any((job) => job['isHistoricalListing'] == true) ||
        (_pesoFormData.isEmpty &&
            _resumeData.isEmpty &&
            _accountProfile['aiMatchingExtraction'] is! Map)) {
      return;
    }
    final now = DateTime.now();
    if (_lastCareerRecommendationAttempt != null &&
        now.difference(_lastCareerRecommendationAttempt!) <
            const Duration(minutes: 2)) {
      return;
    }
    _lastCareerRecommendationAttempt = now;
    _refreshingCareerRecommendations = true;
    try {
      final result = await PesoApiClient.evaluateCareerRecommendations();
      if (!mounted ||
          result['status'] != 'ready' ||
          result['results'] is! List) {
        return;
      }
      setState(() {
        _careerRecommendations = <String, dynamic>{
          'status': 'ready',
          'jobId': null,
          'modelVersion': result['modelVersion'],
          'results': result['results'],
        };
        if (!_hasManuallySelectedJob) {
          final ranked = _filteredAvailableJobs();
          _selectedJob = ranked.isEmpty ? null : ranked.first;
        }
      });
    } on PesoApiException catch (error) {
      debugPrint('[JOBS] Mini-AI recommendations unavailable: ${error.code}');
    } catch (_) {
      debugPrint('[JOBS] Mini-AI recommendations could not be refreshed.');
    } finally {
      _refreshingCareerRecommendations = false;
      if (_careerRecommendationsStale && mounted) {
        _careerRecommendationsStale = false;
        _lastCareerRecommendationAttempt = null;
        unawaited(_refreshCareerRecommendations());
      }
    }
  }

  void _initializeAIProfileData() {
    _nameController = TextEditingController(text: 'Unknown Applicant');
    _titleController = TextEditingController(text: 'General Professional');
    _bioController = TextEditingController(text: 'Walang bio na nakuha.');

    if (widget.aiProfileData != null && widget.aiProfileData!.isNotEmpty) {
      final data = widget.aiProfileData!;
      _aiProfileData = Map<String, dynamic>.from(data);

      _userName = data['fullName'] ?? 'Applicant';
      _userTitle = data['professionalTitle'] ?? 'Professional';

      _nameController.text = _userName;
      _titleController.text = _userTitle;
      _bioController.text = data['bilingualBio'] ?? 'Walang bio na nakuha.';

      if (data['skills'] != null) {
        _userSkills = List<String>.from(data['skills']);
      }
    }
  }

  Future<void> _showRequiredOnboarding() async {
    final uid = _dashboardSessionUid;
    final currentUid = Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    if (!OnboardingPromptGuard.canPrompt(
      mounted: mounted,
      loggingOut: _isLoggingOut,
      dashboardUid: uid,
      currentUid: currentUid,
      dashboardRouteIsCurrent: ModalRoute.of(context)?.isCurrent == true,
      welcomeFinished: _welcomeFinished,
      alreadyShown: _onboardingModalShown,
      documentsLoaded: _accountDocuments.isNotEmpty,
    )) {
      return;
    }
    if (_accountDocuments['resumeSubmitted'] == true &&
        _accountDocuments['formSubmitted'] == true) {
      return;
    }
    _onboardingModalShown = true;
    await _runRequiredSetup(uid);
  }

  bool get _hasPrivacyConsent {
    final consent = _accountProfile['privacyConsent'];
    return consent is Map &&
        (consent['personalDataConsentAt']?.toString() ?? '').isNotEmpty;
  }

  /// Required for every job seeker, including one who signed in with Google
  /// without registering: (1) agree to the Privacy Notice, (2) make or upload
  /// a resume (JobKonek reads it on the PESO server and suggests NSRP fields),
  /// (3) finish NSRP
  /// Form 1. None of these can be skipped; the only way out is Log out.
  /// Once the resume and the form are both saved, this never shows again.
  Future<void> _runRequiredSetup(String? uid) async {
    while (true) {
      if (!mounted || !_sameSignedInApplicant(uid) || _isLoggingOut) return;
      final resumeMissing = _accountDocuments['resumeSubmitted'] != true;
      final nsrpMissing = _accountDocuments['formSubmitted'] != true;
      if (!resumeMissing && !nsrpMissing) {
        AppToast.success(
          context,
          'All set! Your resume and NSRP Form 1 are saved.',
        );
        return;
      }
      final step = !_hasPrivacyConsent
          ? 'consent'
          : resumeMissing
          ? 'resume'
          : 'nsrp';
      final choice = await _onboardingDialog.show(
        context: context,
        builder: (_) => RequiredSetupDialog(
          step: step,
          resumeDone: !resumeMissing,
          nsrpDone: !nsrpMissing,
        ),
      );
      if (!mounted || !_sameSignedInApplicant(uid) || _isLoggingOut) return;
      switch (choice) {
        case 'logout':
          await _logoutAndReturnToLanding();
          return;
        case 'consent':
          try {
            final now = DateTime.now().toUtc().toIso8601String();
            await PesoApiClient.savePrivacyConsent(
              termsAcceptedAt: now,
              personalDataConsentAt: now,
              policyVersion: pesoPrivacyNoticeVersion,
            );
          } catch (_) {
            if (mounted) {
              AppToast.error(
                context,
                'Could not save your agreement. Check your connection.',
              );
            }
          }
        case 'build':
          await _openResumeBuilder();
        case 'upload':
          await _uploadResumeAndFillNsrp();
        case 'nsrp':
          await openRequiredNsrpForm(
            resumeAlreadySaved: !resumeMissing,
            readSavedResume: _readSavedResumeNsrpAutofill,
            editForm: _editOfficialNsrp,
          );
        default:
          // Closed some other way (e.g. a sign-out elsewhere): stop here.
          return;
      }
      if (!mounted || !_sameSignedInApplicant(uid)) return;
      await _loadAccountProfile();
    }
  }

  Future<void> _chooseResumePath() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Resume onboarding'),
        content: const Text(
          'Use the current resume builder or upload an existing document.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'upload'),
            child: const Text('Upload resume'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'build'),
            child: const Text('Create resume'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'build') await _openResumeBuilder();
    if (choice == 'upload') await _uploadResumeAndFillNsrp();
  }

  /// Upload a resume file; JobKonek reads it on the PESO server and suggests
  /// fields for NSRP Form 1.
  Future<void> _uploadResumeAndFillNsrp() async {
    {
      final saved = await _replacePdf('resume_upload');
      if (saved && mounted && await _shouldFillNsrpFromResume() && mounted) {
        final uploaded = _pendingResumeExtraction;
        final read = await readResumeForNsrpAutofill(
          context,
          artifacts: uploaded == null
              ? const <ProfileArtifactInput>[]
              : <ProfileArtifactInput>[uploaded],
          source: 'resume_upload',
          profileWillBeSaved: true,
        );
        _resumeProcessingConsentGranted = read.consented;
        _resumeReadingDeclined = !read.consented;
        if (!read.consented && uploaded != null) {
          _pendingResumeExtraction = uploaded.withoutProfileProcessingConsent();
        }
        if (mounted) await _editOfficialNsrp(aiAutofill: read.autofill);
      }
    }
  }

  /// "Send Application to PESO" from Outcomes. The server checks and sends;
  /// a missing Resume or PESO Form opens its editor.
  Future<void> _sendToPeso(Map<String, dynamic> application) async {
    final changed = await showPesoSubmissionSheet(
      context,
      application: application,
      onFixResume: () => unawaited(_chooseResumePath()),
      onFixNsrp: () => unawaited(_editOfficialNsrp()),
      onFixAccount: () => setState(() => _selectedIndex = 3),
    );
    if (changed && mounted) await _loadMyApplications();
  }

  /// A new resume can fill the NSRP Form. The first time this always
  /// happens; when a form is already saved the applicant chooses. Saved
  /// answers stay as they are: only empty fields get the resume's details.
  Future<bool> _shouldFillNsrpFromResume() async {
    if (_accountDocuments['formSubmitted'] != true) return true;
    if (!mounted) return false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Use this resume on your NSRP Form?'),
        content: const Text(
          'JobKonek can read your new resume on the PESO server and suggest '
          'the empty parts of your NSRP Form 1. Your saved answers stay the '
          'same, and you check every suggestion before saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            key: const Key('resume-fill-nsrp-yes'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes, fill my form'),
          ),
        ],
      ),
    );
    return answer == true;
  }

  Future<void> _restartResumeNsrpFlow() async {
    final step = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restart Resume — NSRP Flow'),
        content: const Text(
          'Choose which saved profile step to continue. Your existing information will not be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'nsrp'),
            child: const Text('Edit NSRP Form 1'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'resume'),
            child: const Text('Create or upload resume'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (step == 'resume') await _chooseResumePath();
    if (step == 'nsrp') await _editOfficialNsrp();
  }

  /// Education/experience/skills answers saved by one editor, reused by the
  /// other so the applicant is not asked the same questions twice.
  static Map<String, dynamic> _essentialsOf(Map<String, dynamic> data) {
    final essentials = data['applicantEssentials'];
    return essentials is Map
        ? Map<String, dynamic>.from(essentials)
        : const <String, dynamic>{};
  }

  Future<void> _openResumeBuilder() async {
    if (_workspaceOpen) return;
    _workspaceOpen = true;
    final saving = <Future<void>>[];
    try {
      await _pushResumeBuilder(saving);
    } finally {
      _workspaceOpen = false;
    }
    // Saving can open the NSRP Form, so it runs after the builder closed.
    await Future.wait(saving);
  }

  Future<void> _pushResumeBuilder(List<Future<void>> saving) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ResumeBuilderWizard(
          knownEssentials: _essentialsOf(_pesoFormData),
          initialValues: <String, String>{
            'firstName': _accountProfile['firstName']?.toString() ?? '',
            'lastName': _accountProfile['lastName']?.toString() ?? '',
            'email': _accountProfile['email']?.toString() ?? '',
            'phone': _accountProfile['phoneNumber']?.toString() ?? '',
          },
          onComplete: (payload) {
            Navigator.of(context).pop();
            saving.add(_saveBuiltResume(payload));
          },
        ),
      ),
    );
  }

  Future<void> _saveBuiltResume(Map<String, dynamic> payload) async {
    final rawData = payload['resumeData'];
    if (rawData is! Map) return;
    final loading = PesoLoadingLine.show(
      context,
      title: 'Saving your resume…',
      message: 'Please wait. Do not close the app.',
    );
    try {
      await PesoApiClient.saveOnboarding(<String, dynamic>{
        'resumeData': Map<String, dynamic>.from(rawData),
      });
      final artifact = ProfileArtifactInput.fromBridgePayload(
        payload['artifact'],
      );
      var documentConfirmed = false;
      if (artifact != null) {
        final saved = await ProfileArtifactService.saveArtifacts([artifact]);
        final artifactId = saved.records.length == 1
            ? saved.records.single['id']?.toString().trim() ?? ''
            : '';
        documentConfirmed = saved.warnings.isEmpty && artifactId.isNotEmpty;
        if (!documentConfirmed && mounted) {
          AppToast.warning(
            context,
            'Resume details saved; PDF upload needs a retry.',
          );
        }
      }
      if (documentConfirmed) {
        final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
        await ApplicantDraftService.clear(uid, 'resume');
      }
      await _loadAccountProfile();
      loading.close();
      if (!mounted) return;
      _matchAgainstUpdatedProfile(
        'Your resume was updated. Check this job again.',
      );
      AppToast.success(context, 'Your resume was saved.');
      if (await _shouldFillNsrpFromResume() && mounted) {
        final resumeText = (payload['aiText'] ?? payload['data'] ?? '')
            .toString()
            .trim();
        final read = await readResumeForNsrpAutofill(
          context,
          rawText: resumeText.isEmpty
              ? ''
              : '--- RESUME BUILDER ---\n$resumeText',
          source: 'resume_builder',
          profileWillBeSaved: true,
        );
        _resumeProcessingConsentGranted = read.consented;
        _resumeReadingDeclined = !read.consented;
        if (mounted) await _editOfficialNsrp(aiAutofill: read.autofill);
      } else {
        setState(() => _selectedIndex = 1);
        unawaited(_retryAiExtraction());
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Could not sync the resume. Your encrypted draft remains available.',
        );
      }
    } finally {
      loading.close();
    }
  }

  Future<void> _loadAccountProfile() async {
    final requestUid = _dashboardSessionUid;
    try {
      final data = await AuthService.getCurrentUserProfile();
      if (data.isEmpty || !_sameSignedInApplicant(requestUid)) return;

      final preferences = data['preferences'] is Map
          ? Map<String, dynamic>.from(data['preferences'] as Map)
          : <String, dynamic>{};
      final darkMode = preferences['darkMode'] == true;
      final savedOutcomes = data['assessmentOutcomes'];
      final aiProfile = data['aiProfile'] is Map
          ? Map<String, dynamic>.from(data['aiProfile'] as Map)
          : <String, dynamic>{};
      final fullName = (data['displayName'] as String?)?.trim();
      final resumeData = data['resumeData'] is Map
          ? Map<String, dynamic>.from(data['resumeData'] as Map)
          : <String, dynamic>{};
      final pesoFormData = data['pesoFormData'] is Map
          ? Map<String, dynamic>.from(data['pesoFormData'] as Map)
          : <String, dynamic>{};
      var profileArtifacts = <Map<String, dynamic>>[];
      var documentStatus = <String, dynamic>{};
      try {
        documentStatus = await PesoApiClient.getAccountDocuments();
      } catch (_) {
        // If the API is unavailable, do not mistakenly report missing records.
      }
      try {
        profileArtifacts =
            await ProfileArtifactService.getCurrentUserArtifacts();
      } catch (error) {
        debugPrint('[PROFILE] Could not load saved documents: $error');
      }
      // A queued network response can resolve after Firebase signs out.
      // Never apply the former applicant's documents to a closing dashboard.
      if (!_sameSignedInApplicant(requestUid)) return;

      setState(() {
        _resumeData = resumeData.isNotEmpty ? resumeData : _resumeData;
        _pesoFormData = pesoFormData.isNotEmpty ? pesoFormData : _pesoFormData;
        _profileArtifacts = profileArtifacts
            .where((item) => item['category'] != 'profile_photo')
            .toList();
        _accountProfile = data;
        if (documentStatus.isNotEmpty) _accountDocuments = documentStatus;
        final sorted = _filteredAvailableJobs();
        if (!_hasManuallySelectedJob && sorted.isNotEmpty) {
          _selectedJob = sorted.first;
        }
        // Backend extraction status is authoritative after refresh/login.
        // An offline warning from the previous screen must not hide a saved
        // extraction, nor may an old profile imply that the latest retry worked.
        final persistedStatus = data['aiExtractionStatus']?.toString();
        _aiUnavailable =
            persistedStatus == 'failed' ||
            (persistedStatus != 'completed' &&
                aiProfile.isEmpty &&
                (widget.aiExtractionUnavailable || _aiProfileData.isEmpty));
        _aiProfileData =
            widget.aiProfileData != null && widget.aiProfileData!.isNotEmpty
            ? Map<String, dynamic>.from(widget.aiProfileData!)
            : aiProfile;
        if (fullName != null && fullName.isNotEmpty) _userName = fullName;
        // The preferences GET can finish after the applicant selects a new
        // language in the welcome modal. Do not overwrite that new selection
        // with an older English preference from an in-flight request.
        if (!_languageChosenInThisSession &&
            preferences['language'] is String) {
          _selectedLanguage = preferences['language'] as String;
        }
        if (preferences['emailNotifications'] is bool) {
          _emailNotifications = preferences['emailNotifications'] as bool;
        }
        if (preferences['appNotifications'] is bool) {
          _appNotifications = preferences['appNotifications'] as bool;
        }
        _shareNsrpProfile = preferences['shareNsrpProfile'] == true;
        if (savedOutcomes is List) {
          _assessmentOutcomes
            ..clear()
            ..addAll(
              savedOutcomes.whereType<Map>().map(
                (item) => Map<String, dynamic>.from(item),
              ),
            );
        }
        if (!_aiUnavailable &&
            widget.aiProfileData == null &&
            aiProfile.isNotEmpty) {
          final savedTitle = data['professionalTitle']?.toString().trim() ?? '';
          final savedBio = data['bio']?.toString().trim() ?? '';
          _userTitle = savedTitle.isNotEmpty
              ? savedTitle
              : (aiProfile['professionalTitle']?.toString() ?? _userTitle);
          _nameController.text = _userName;
          _titleController.text = _userTitle;
          _bioController.text = savedBio.isNotEmpty
              ? savedBio
              : (aiProfile['bilingualBio']?.toString() ?? _bioController.text);
          final skills = aiProfile['skills'];
          if (skills is List) {
            _userSkills = skills.map((item) => item.toString()).toList();
          }
        } else if (widget.aiProfileData == null) {
          _nameController.text = _userName;
        }
      });
      ThemePreferences.applyProfileDarkMode(darkMode);
      unawaited(_translateSelectedJob());
      unawaited(_refreshCareerRecommendations());
      if (_accountDocuments.isNotEmpty &&
          !_onboardingModalShown &&
          _welcomeFinished &&
          _sameSignedInApplicant(requestUid)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_sameSignedInApplicant(requestUid)) {
            unawaited(_showRequiredOnboarding());
          }
        });
      }
      final photoId = data['photoArtifactId']?.toString() ?? '';
      if (data['avatarStyle'] == 'photo' &&
          photoId.isNotEmpty &&
          photoId != _loadedPhotoId) {
        await _loadProfilePhoto(photoId);
      }
    } catch (error) {
      debugPrint('[PROFILE] Could not load user profile: $error');
    }
  }

  /// The saved NSRP Form or resume changed: older scores no longer apply.
  /// Mark them for a recheck and rank the jobs again right away (the normal
  /// two-minute pause between rankings is skipped for this).
  void _matchAgainstUpdatedProfile(String reason) {
    setState(() {
      markReadinessReportsForRecheck(_assessmentOutcomes, reason: reason);
    });
    unawaited(_persistOutcomes());
    _lastCareerRecommendationAttempt = null;
    unawaited(_refreshCareerRecommendations());
  }

  /// Adds the Go % score (from the latest ranking of all active jobs against
  /// the saved NSRP Form and resume) to each job, so the Job Feed can list
  /// jobs at 50% and up under "Match" and the rest under "Job Vacancies".
  List<Map<String, dynamic>> _withQualificationScores(
    List<Map<String, dynamic>> jobs,
  ) {
    final saved = _accountProfile['latestAiJobMatch'];
    final ranking =
        _careerRecommendations ??
        (saved is Map && saved['jobId'] == null ? saved : null);
    final matches = <String, Map<String, dynamic>>{
      for (final match in qualificationMatches(ranking, limit: 1 << 20))
        match['jobId'] as String: match,
    };
    if (matches.isEmpty) return jobs;
    return jobs.map((job) {
      final match = matches[job['id']?.toString()];
      if (match == null || job['isHistoricalListing'] == true) return job;
      return <String, dynamic>{
        ...job,
        'qualificationScore': match['score'],
        'inMatchFeed': match['inMatchFeed'],
        'matchPreferredOccupations': match['preferredOccupations'],
        'matchCheckedSkills': match['checkedSkills'],
      };
    }).toList();
  }

  /// Below 50%: the applicant answers the 10 MRQ questions as an appeal.
  /// The Go score is not changed; the appeal result is saved separately and,
  /// when it does not pass, an AI action plan is added to the report.
  Future<void> _answerMrqAppeal(Map<String, dynamic> report) async {
    if (_appealReportId != null) return;
    final jobId = report['jobId']?.toString() ?? '';
    final jobs = _availableJobs
        .where((job) => job['id']?.toString() == jobId)
        .toList();
    if (jobId.isEmpty || jobs.isEmpty) {
      AppToast.info(
        context,
        'This job is no longer in the active feed. Check the latest openings.',
      );
      return;
    }
    final screening = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => JobReadinessDialog(job: jobs.first, primary: _primary),
    );
    if (!mounted || screening == null) return;
    final responses = screening['answers'];
    if (responses is! Map || responses.length < 10) {
      AppToast.warning(context, 'Answer all 10 MRQ questions to appeal.');
      return;
    }
    final requestId = report['createdAt']?.toString() ?? jobId;
    final answers = Map<String, String>.from(responses);
    setState(() {
      _appealReportId = requestId;
      report['answers'] = answers;
      report['questionnaireStatus'] = 'completed';
      report['mrqGuidance'] = <String, dynamic>{
        'strengths': screening['strengths'],
        'improvements': screening['improvements'],
        'nextSteps': screening['nextSteps'],
      };
      report['mrqAppeal'] = <String, dynamic>{
        'answeredAt': DateTime.now().toUtc().toIso8601String(),
        'passed': mrqAppealPasses(answers),
      };
      report.remove('actionPlan');
    });
    try {
      if (qualificationStageFor(report) == QualificationStage.actionPlan) {
        report['actionPlan'] = buildQualificationActionPlan(
          report,
          feedback: await _feedbackForActionPlan(report, jobId),
        );
      }
      await _persistOutcomes();
      if (!mounted) return;
      if (qualificationStageFor(report) == QualificationStage.appealPassed) {
        AppToast.success(
          context,
          'Appeal passed: you are pre-vetted for this job. PESO will confirm.',
        );
      } else {
        AppToast.info(
          context,
          'Your appeal did not meet the rule yet. Your AI action plan is ready.',
        );
      }
    } finally {
      if (mounted) setState(() => _appealReportId = null);
    }
  }

  /// The Gemini explanation of the saved Go result, used to write the action
  /// plan. Falls back to the saved explanation; never blocks the plan.
  Future<Map<String, dynamic>?> _feedbackForActionPlan(
    Map<String, dynamic> report,
    String jobId,
  ) async {
    final saved = report['jobFeedback'];
    final savedFeedback = saved is Map
        ? Map<String, dynamic>.from(saved)
        : null;
    if (savedFeedback?['feedback'] is Map &&
        (savedFeedback!['feedback'] as Map)['explanationSource'] == 'gemini') {
      return savedFeedback;
    }
    try {
      final fresh = await PesoApiClient.explainJobMatch(jobId: jobId)
          .timeout(const Duration(seconds: 25));
      if (fresh['feedback'] is Map) {
        report['jobFeedback'] = <String, dynamic>{
          'feedback': fresh['feedback'],
          'recommendations': fresh['recommendations'] ?? const [],
        };
        return Map<String, dynamic>.from(report['jobFeedback'] as Map);
      }
    } catch (_) {
      debugPrint('[QUALIFICATION] AI explanation unavailable for action plan.');
    }
    return savedFeedback;
  }

  Future<void> _retryAiExtraction() async {
    if (_retryingAi) return;
    if (!await _ensureResumeProcessingConsent()) return;
    setState(() => _retryingAi = true);
    try {
      final safeText = buildOnboardingAiEvidence(
        resumeData: _resumeReadingDeclined
            ? const <String, dynamic>{}
            : _resumeData,
        pesoFormData: _pesoFormData,
        onboardingText:
            widget.initialOnboardingText ??
            _accountProfile['onboardingText']?.toString(),
      );
      final pendingResume = _pendingResumeExtraction;
      final newResume = pendingResume?.withProfileProcessingConsent();
      final retryArtifacts = newResume == null
          ? widget.retryArtifacts
                .map(
                  (artifact) =>
                      artifact.category == 'resume_upload' ||
                          artifact.category == 'nsrp_form'
                      ? artifact.withProfileProcessingConsent()
                      : artifact,
                )
                .toList(growable: false)
          : <ProfileArtifactInput>[newResume];
      final extracted = await PesoAIEngine.generateProfile(
        artifacts: retryArtifacts,
        rawText: safeText,
      );
      final existingProfile = <String, dynamic>{
        ..._aiProfileData,
        'professionalTitle': _titleController.text.trim().isNotEmpty
            ? _titleController.text.trim()
            : _userTitle,
        'skills': _userSkills.isNotEmpty
            ? _userSkills
            : _aiProfileData['skills'],
        'bilingualBio': _bioController.text.trim().isNotEmpty
            ? _bioController.text.trim()
            : _aiProfileData['bilingualBio'],
      };
      final profileForUi = preserveEditableProfileFieldsOnEmptyExtraction(
        extracted: extracted,
        existing: existingProfile,
      );
      if (profileForUi.isEmpty) {
        throw const FormatException('Empty extraction');
      }
      // The hosted profile job already persisted the verified extraction.
      if (!mounted) return;
      setState(() {
        _aiUnavailable = false;
        _aiProfileData = profileForUi;
        _userSkills = profileForUi['skills'] is List
            ? List<String>.from(profileForUi['skills'])
            : [];
        _userTitle = profileForUi['professionalTitle']?.toString() ?? '';
        _titleController.text = _userTitle;
        _bioController.text = profileForUi['bilingualBio']?.toString() ?? '';
      });
      _pendingResumeExtraction = null;
      // New verified facts were saved: rank the jobs again with them.
      _lastCareerRecommendationAttempt = null;
      unawaited(_refreshCareerRecommendations());
      AppToast.success(context, 'Hosted resume extraction was completed.');
    } catch (error) {
      debugPrint(
        '[PROFILE] Hosted resume retry unavailable (${error.runtimeType}).',
      );
      if (mounted) {
        AppToast.warning(
          context,
          'Hosted resume extraction is still unavailable. Your source forms remain accessible.',
        );
      }
    } finally {
      if (mounted) setState(() => _retryingAi = false);
    }
  }

  bool get _hasProfileDocumentProcessingSource =>
      _pendingResumeExtraction?.includeInProfileWorker == true ||
      widget.retryArtifacts.any(
        (artifact) => artifact.includeInProfileWorker,
      ) ||
      _accountDocuments['resumeSubmitted'] == true ||
      _accountDocuments['formSubmitted'] == true ||
      _resumeData.isNotEmpty ||
      (widget.initialOnboardingText ??
              _accountProfile['onboardingText']?.toString() ??
              '')
          .trim()
          .isNotEmpty;
  Future<bool> _ensureResumeProcessingConsent() async {
    if (!_hasProfileDocumentProcessingSource ||
        _resumeProcessingConsentGranted) {
      return true;
    }
    final agreed = await askResumeProcessingConsent(
      context,
      profileWillBeSaved: true,
    );
    if (!mounted) return false;
    _resumeProcessingConsentGranted = agreed;
    _resumeReadingDeclined = !agreed;
    if (!agreed) {
      final pending = _pendingResumeExtraction;
      if (pending != null) {
        _pendingResumeExtraction = pending.withoutProfileProcessingConsent();
      }
      AppToast.info(
        context,
        'Okay — JobKonek will not read your documents for suggestions. Please fill in the form yourself.',
      );
    }
    return agreed;
  }

  Future<Map<String, dynamic>?> _readSavedResumeNsrpAutofill() async {
    final read = await readSavedResumeForNsrpAutofill(
      context,
      savedArtifacts: _profileArtifacts,
    );
    if (read == null) return null;
    _resumeProcessingConsentGranted = read.consented;
    _resumeReadingDeclined = !read.consented;
    return read.autofill;
  }

  Future<void> _editOfficialNsrp({Map<String, dynamic>? aiAutofill}) async {
    if (_regeneratingNsrp || _workspaceOpen) return;
    _workspaceOpen = true;
    final saving = <Future<void>>[];
    try {
      await _pushOfficialNsrp(saving, aiAutofill: aiAutofill);
    } finally {
      _workspaceOpen = false;
    }
    await Future.wait(saving);
  }

  Future<void> _pushOfficialNsrp(
    List<Future<void>> saving, {
    Map<String, dynamic>? aiAutofill,
  }) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PesoRegistrationWizard(
          savedFormData: _pesoFormData,
          aiAutofill: aiAutofill,
          knownEssentials: _essentialsOf(_resumeData),
          initialValues: <String, String>{
            'firstName': _accountProfile['firstName']?.toString() ?? '',
            'lastName': _accountProfile['lastName']?.toString() ?? '',
            'email': _accountProfile['email']?.toString() ?? '',
            'phone': _accountProfile['phoneNumber']?.toString() ?? '',
          },
          onComplete: (payload) {
            if (_regeneratingNsrp) return;
            _regeneratingNsrp = true;
            Navigator.of(context).pop();
            saving.add(_saveRegeneratedNsrp(payload));
          },
        ),
      ),
    );
  }

  Future<void> _saveRegeneratedNsrp(Map<String, dynamic> payload) async {
    final loading = PesoLoadingLine.show(
      context,
      title: 'Saving your NSRP Form 1…',
      message: 'Please wait. Do not close the app.',
    );
    try {
      final form = payload['formData'];
      final artifact = ProfileArtifactInput.fromBridgePayload(
        payload['artifact'],
      );
      if (form is! Map ||
          artifact == null ||
          artifact.category != 'nsrp_form' ||
          artifact.mimeType != 'application/pdf') {
        throw const FormatException('Updated Form 1 PDF missing.');
      }
      final saved = await ProfileArtifactService.saveArtifacts([artifact]);
      final artifactId = saved.records.length == 1
          ? saved.records.single['id']?.toString().trim() ?? ''
          : '';
      if (saved.warnings.isNotEmpty || artifactId.isEmpty) {
        throw StateError(
          saved.warnings.isEmpty
              ? 'Updated PDF was not saved with a usable document ID.'
              : saved.warnings.join(' '),
        );
      }
      await PesoApiClient.saveOnboarding(<String, dynamic>{
        'pesoFormData': Map<String, dynamic>.from(form),
      });
      await ApplicantDraftService.clear(
        FirebaseAuth.instance.currentUser?.uid ?? '',
        'nsrp',
      );
      await _loadAccountProfile();
      loading.close();
      if (mounted) {
        _matchAgainstUpdatedProfile(
          'Your NSRP Form 1 was updated. Check this job again.',
        );
        AppToast.success(context, 'Updated NSRP Form 1 and PDF saved.');
        setState(() => _selectedIndex = 1);
        unawaited(_retryAiExtraction());
      }
    } catch (error) {
      debugPrint('[NSRP] Revision sync failed (${error.runtimeType}).');
      if (mounted) {
        AppToast.error(
          context,
          'Saving the updated NSRP PDF failed. Please review and retry.',
        );
      }
    } finally {
      loading.close();
      _regeneratingNsrp = false;
    }
  }

  Future<void> _saveNsrpForm(Map<String, dynamic> updatedForm) async {
    await PesoApiClient.saveOnboarding(<String, dynamic>{
      'pesoFormData': updatedForm,
    });
    await _loadAccountProfile();
    if (mounted) {
      AppToast.success(context, 'Your NSRP form details were saved in PESO.');
    }
  }

  /// Users can replace their own stored PDF. The old version remains in
  /// private GridFS for audit/history, and only the newest is shown first.
  Future<bool> _replacePdf(String category) async {
    if (!const {
      'resume_upload',
      'resume_builder',
      'nsrp_form',
    }.contains(category)) {
      if (mounted) {
        AppToast.error(context, 'This document type cannot be replaced.');
      }
      return false;
    }
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'pdf',
          'jpg',
          'jpeg',
          'png',
          'webp',
          'bmp',
          'gif',
        ],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return false;
      if (_uploadingDocument) return false;
      final file = picked.files.single;
      final bytes = file.bytes;
      final validPdf =
          bytes != null &&
          bytes.length >= 5 &&
          bytes[0] == 0x25 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x44 &&
          bytes[3] == 0x46 &&
          bytes[4] == 0x2d;
      final validPng =
          bytes != null &&
          bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4e &&
          bytes[3] == 0x47;
      final validJpg =
          bytes != null &&
          bytes.length >= 3 &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[2] == 0xff;
      final validWebp =
          bytes != null &&
          bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
      final validGif =
          bytes != null &&
          bytes.length >= 6 &&
          [
            'GIF87a',
            'GIF89a',
          ].contains(String.fromCharCodes(bytes.sublist(0, 6)));
      final validBmp =
          bytes != null &&
          bytes.length >= 2 &&
          bytes[0] == 0x42 &&
          bytes[1] == 0x4d;
      if (bytes == null ||
          bytes.length > ProfileArtifactService.maxArtifactBytes ||
          !(validPdf ||
              validPng ||
              validJpg ||
              validWebp ||
              validBmp ||
              validGif)) {
        if (mounted) {
          AppToast.error(
            context,
            'Choose a PDF, JPG, PNG, WebP, BMP, or GIF document under 20 MB.',
          );
        }
        return false;
      }
      final newCategory = category == 'nsrp_form'
          ? 'nsrp_form'
          : 'resume_upload';
      _uploadingDocument = true;
      if (mounted) AppToast.info(context, 'Uploading ${file.name}…');
      final uploaded = await PesoApiClient.uploadArtifact(
        fileName: file.name,
        category: newCategory,
        mimeType: validPdf
            ? 'application/pdf'
            : validPng
            ? 'image/png'
            : validJpg
            ? 'image/jpeg'
            : validWebp
            ? 'image/webp'
            : validBmp
            ? 'image/bmp'
            : 'image/gif',
        bytes: bytes,
      );
      final artifactId = uploaded['id']?.toString().trim() ?? '';
      if (artifactId.isEmpty) {
        throw StateError('The document upload returned no artifact ID.');
      }
      if (newCategory == 'resume_upload') {
        _pendingResumeExtraction = ProfileArtifactInput(
          fileName: file.name,
          category: 'resume_upload',
          mimeType: validPdf
              ? 'application/pdf'
              : validPng
              ? 'image/png'
              : validJpg
              ? 'image/jpeg'
              : validWebp
              ? 'image/webp'
              : validBmp
              ? 'image/bmp'
              : 'image/gif',
          bytes: bytes,
          storedArtifactId: artifactId,
        );
        try {
          await PesoApiClient.saveOnboarding(<String, dynamic>{
            'resumeData': <String, dynamic>{
              ..._resumeData,
              'fileName': file.name,
              'lastDocumentUpdatedAt': DateTime.now().toUtc().toIso8601String(),
            },
          });
        } catch (_) {
          if (mounted) {
            AppToast.warning(
              context,
              'The revised PDF was uploaded, but resume metadata needs a refresh.',
            );
          }
        }
      }
      await _loadAccountProfile();
      if (mounted) {
        AppToast.success(
          context,
          'Revised resume/document saved to your PESO account.',
        );
        if (newCategory == 'resume_upload' &&
            _accountDocuments['formSubmitted'] == true) {
          setState(() => _selectedIndex = 1);
        }
      }
      return true;
    } on PesoApiException catch (error) {
      if (mounted) AppToast.error(context, error.message);
      return false;
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'Could not save the PDF. Try again.');
      }
      return false;
    } finally {
      _uploadingDocument = false;
    }
  }

  Future<void> _loadProfilePhoto(String artifactId) async {
    try {
      final bytes = await PesoApiClient.readArtifactBytes(artifactId);
      if (!mounted) return;
      setState(() {
        _loadedPhotoId = artifactId;
        _profilePhotoBytes = bytes;
      });
    } catch (_) {
      if (mounted) {
        AppToast.warning(
          context,
          'Your profile photo could not be loaded. You can choose another photo from My Account.',
        );
      }
    }
  }

  Future<void> _setAvatarStyle(String style) async {
    if (!pesoAvatarStyles.contains(style)) return;
    try {
      await PesoApiClient.updateProfile(<String, dynamic>{
        'avatarStyle': style,
      });
      await _loadAccountProfile();
      if (mounted) AppToast.success(context, 'Your avatar has been saved.');
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'Could not save your avatar. Try again.');
      }
    }
  }

  Future<void> _uploadProfilePhoto() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
        if (mounted) {
          AppToast.warning(
            context,
            'Choose a JPG or PNG profile photo smaller than 3 MB.',
          );
        }
        return;
      }
      final extension = (file.extension ?? '').toLowerCase();
      final uploaded = await PesoApiClient.uploadArtifact(
        fileName: file.name,
        category: 'profile_photo',
        mimeType: extension == 'png' ? 'image/png' : 'image/jpeg',
        bytes: bytes,
      );
      if ((uploaded['id']?.toString().trim() ?? '').isEmpty) {
        throw StateError('The profile-photo upload returned no artifact ID.');
      }
      await _loadAccountProfile();
      if (mounted) {
        AppToast.success(context, 'Profile photo uploaded privately to PESO.');
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Your profile photo could not be uploaded. Use a valid JPG or PNG and try again.',
        );
      }
    }
  }

  Future<void> _savePersonalEdits() async {
    final nameParts = _nameController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.trim().isNotEmpty)
        .toList();
    final firstName = nameParts.isEmpty ? '' : nameParts.first;
    final lastName = nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';
    if (firstName.isEmpty || lastName.isEmpty) {
      AppToast.warning(
        context,
        'Complete your name in My Account before saving.',
      );
      setState(() => _selectedIndex = 4);
      return;
    }
    try {
      await AuthService.saveAccountProfile({
        'firstName': firstName,
        'lastName': lastName,
        'phoneNumber': _accountProfile['phoneNumber']?.toString() ?? '',
        'location': _accountProfile['location']?.toString() ?? '',
        'educationLevel': _accountProfile['educationLevel']?.toString() ?? '',
        'employmentStatus':
            _accountProfile['employmentStatus']?.toString() ?? '',
        'professionalTitle': _titleController.text.trim(),
        'bio': _bioController.text.trim(),
      });
      await _loadAccountProfile();
      if (mounted) {
        AppToast.success(
          context,
          'Your personal profile changes were saved. Extracted resume details remain unchanged.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Could not save your profile. Please try again.',
        );
      }
    }
  }

  Future<void> _saveAccountProfile(Map<String, dynamic> updates) async {
    final previousEducation =
        _accountProfile['educationLevel']?.toString().trim() ?? '';
    await AuthService.saveAccountProfile(updates);
    final latest = await AuthService.getCurrentUserProfile();
    if (!mounted) return;
    final educationChanged =
        previousEducation !=
        (latest['educationLevel']?.toString().trim() ?? '');
    setState(() {
      _accountProfile = latest;
      _userName = latest['displayName']?.toString() ?? _userName;
      if (educationChanged) {
        markReadinessReportsForRecheck(
          _assessmentOutcomes,
          reason: 'Your education in My Account was updated.',
        );
      }
    });
    if (educationChanged) await _persistOutcomes();
  }

  Future<void> _persistPreferences() async {
    try {
      await AuthService.savePreferences({
        'language': _selectedLanguage,
        'emailNotifications': _emailNotifications,
        'appNotifications': _appNotifications,
        'darkMode': PesoTheme.themeMode.value == ThemeMode.dark,
        'shareNsrpProfile': _shareNsrpProfile,
      });
    } catch (error) {
      debugPrint('[PROFILE] Could not save preferences: $error');
      if (mounted) {
        AppToast.error(
          context,
          'Settings could not be saved. Check your connection and retry.',
        );
      }
    }
  }

  Future<void> _persistOutcomes() async {
    try {
      await AuthService.saveAssessmentOutcomes(_assessmentOutcomes);
    } catch (error) {
      debugPrint('[PROFILE] Could not save assessment outcomes: $error');
    }
  }

  @override
  void dispose() {
    _presence.stop();
    _authStateSubscription?.cancel();
    _jobExpiryTimer?.cancel();
    _jobSearchDebounce?.cancel();
    _jobSearchController.dispose();
    _nameController.dispose();
    _titleController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _loadPublicEvents() async {
    if (mounted && !_eventsLoading) {
      setState(() {
        _eventsLoading = true;
        _eventsLoadError = null;
      });
    }
    try {
      final response = await PesoApiClient.publicGetLandingSiteContent();
      final rawEvents = response['events'];
      final events = rawEvents is List
          ? rawEvents
                .whereType<Map>()
                .map((event) => Map<String, dynamic>.from(event))
                .toList()
          : <Map<String, dynamic>>[];
      if (mounted) {
        setState(() {
          _pesoEvents = events;
          _eventsLoadError = null;
          _eventsLoading = false;
        });
      }
    } catch (error) {
      debugPrint('[PROFILE] Could not load PESO calendar events: $error');
      if (mounted) {
        setState(() {
          _eventsLoadError =
              'Could not load PESO events. Check your connection and retry.';
          _eventsLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SpotlightTour(
      key: _tourKey,
      tourId: 'jobseeker-dashboard-v1',
      autoStart: !widget.newRegistration,
      steps: [
        SpotlightStep(
          target: _tourFeedKey,
          title: 'Find opportunities',
          description: 'Use Job Feed to search openings, narrow results by company or category and check role requirements before applying.',
        ),
        SpotlightStep(
          target: _tourProfileKey,
          title: 'Review extracted profile details',
          description: 'Check the information extracted from your documents. Make corrections when needed; matching is guidance, not hiring approval.',
        ),
        if (MediaQuery.sizeOf(context).width < 1100)
          SpotlightStep(
            target: _tourVacanciesKey,
            title: 'Browse current vacancies',
            description: 'Search current PESO openings by role, employer, or location, then open a listing to review its details.',
          ),
        SpotlightStep(
          target: _tourOutcomesKey,
          title: 'Track applications',
          description: 'Open Outcomes to review your saved evaluations, application statuses and recommended next steps.',
        ),
        SpotlightStep(
          target: _tourSettingsKey,
          title: 'Adjust your settings',
          description: 'Control language and notifications here. Your session stays active when you switch pages or use Back.',
        ),
      ],
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          // Back returns to the job feed without revoking the user's session.
          // Only the visible Logout actions call _logoutAndReturnToLanding.
          if (!didPop && _selectedIndex != 0) {
            setState(() => _selectedIndex = 0);
          }
        },
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Stack(
            children: [
              Column(
                children: [
                  _buildTopNavBar(),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.02, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Container(
                        key: ValueKey<int>(_selectedIndex),
                        child: _buildCurrentView(),
                      ),
                    ),
                  ),
                  if (MediaQuery.sizeOf(context).width < 1100)
                    _buildCompactNavigation(),
                ],
              ),
              if (_isLoggingOut) _buildLogoutOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopNavBar() {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compactDesktop = screenWidth < 1700;
    // Phones up to ~420px wide get the tighter header so "JobKonek" fits.
    final smallPhone = screenWidth < 420;
    final theme = Theme.of(context);
    final navText = theme.colorScheme.onSurface;
    if (screenWidth < 1100) {
      return Container(
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: smallPhone ? 10 : 16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: smallPhone ? 44 : 52,
              height: smallPhone ? 44 : 52,
              padding: EdgeInsets.all(smallPhone ? 2 : 4),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [_primary, const Color(0xFF3C8261)],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: _primary.withValues(alpha: 0.2),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipOval(
                child: ColoredBox(
                  color: Colors.white,
                  child: Image.asset(
                    'lib/assets/peso_app_icon.png',
                    width: smallPhone ? 40 : 44,
                    height: smallPhone ? 40 : 44,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            SizedBox(width: smallPhone ? 6 : 10),
            Expanded(
              child: Text(
                'JobKonek',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: navText,
                  fontSize: smallPhone ? 18 : 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Guide me through JobKonek',
              child: TextButton.icon(
                key: const Key('jobseeker-start-tour'),
                icon: const Icon(Icons.tips_and_updates_outlined, size: 15),
                label: const Text('Guide me'),
                onPressed: () =>
                    unawaited(_tourKey.currentState?.start(replay: true)),
                style: TextButton.styleFrom(
                  backgroundColor: _primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            if (screenWidth >= 340)
              IconButton(
                tooltip: 'PESO application notifications',
                visualDensity: VisualDensity.compact,
                icon: _notificationIcon(Icons.notifications_outlined),
                onPressed: () => unawaited(_openNotifications()),
              ),
            // Tabs live in the bottom navigation bar; this menu only holds
            // account actions so nothing is listed twice.
            PopupMenuButton<int>(
              key: const Key('jobseeker-account-menu'),
              tooltip: 'Open account menu',
              position: PopupMenuPosition.under,
              padding: const EdgeInsets.all(4),
              icon: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _selectedIndex == 4
                        ? context.pesoAccent
                        : context.pesoBorder,
                    width: 2,
                  ),
                ),
                child: PesoProfileAvatar(
                  radius: 15,
                  style: _accountProfile['avatarStyle']?.toString() ?? 'person',
                  photoBytes: _profilePhotoBytes,
                  photoUrl: _accountProfile['photoURL']?.toString(),
                ),
              ),
              onSelected: (value) async {
                if (value == 6) {
                  await _logoutAndReturnToLanding();
                } else if (value == 7) {
                  await _openNotifications();
                } else if (value == 8) {
                  widget.onSwitchToAdmin?.call();
                } else {
                  setState(() => _selectedIndex = value);
                }
              },
              itemBuilder: (context) => [
                if (screenWidth < 340)
                  const PopupMenuItem(
                    value: 7,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.notifications_outlined),
                      title: Text('Notifications'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 4,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.manage_accounts_outlined),
                    title: Text('My Account'),
                  ),
                ),
                if (_isAdministrator && widget.onSwitchToAdmin != null)
                  const PopupMenuItem(
                    value: 8,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.admin_panel_settings_outlined),
                      title: Text('Switch to Admin'),
                    ),
                  ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 6,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.logout_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      'Logout',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Container(
      height: 90,
      padding: EdgeInsets.symmetric(horizontal: compactDesktop ? 24 : 50),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_primary, const Color(0xFF3C8261)],
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: _primary.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: ColoredBox(
                    color: Colors.white,
                    child: Image.asset(
                      'lib/assets/peso_app_icon.png',
                      width: 52,
                      height: 52,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 15),
              Text(
                'JobKonek',
                style: TextStyle(
                  color: navText,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          Row(
            key: const Key('jobseeker-desktop-navigation'),
            children: [
              _buildNavTab('Job Feed', 0),
              _buildNavTab('Profile Details', 1),
              _buildNavTab('Vacancies', 5),
              _buildNavTab('Outcomes', 2),
              _buildNavTab('Settings', 3),
            ],
          ),
          Row(
            children: [
              IconButton(
                key: const Key('jobseeker-start-tour'),
                icon: const Icon(Icons.tips_and_updates_outlined, size: 24),
                color: _primary,
                tooltip: 'Guide me through JobKonek',
                onPressed: () =>
                    unawaited(_tourKey.currentState?.start(replay: true)),
              ),
              SizedBox(width: compactDesktop ? 2 : 8),
              IconButton(
                icon: _notificationIcon(Icons.notifications_none, size: 26),
                color: _textLight,
                tooltip: 'View PESO application notifications',
                onPressed: () => unawaited(_openNotifications()),
              ),
              SizedBox(width: compactDesktop ? 8 : 20),
              Container(width: 1, height: 30, color: Colors.grey.shade200),
              SizedBox(width: compactDesktop ? 8 : 20),
              InkWell(
                onTap: () => setState(() => _selectedIndex = 4),
                borderRadius: BorderRadius.circular(28),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      if (!compactDesktop) ...[
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: navText,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              (_accountProfile['location'] as String?)
                                          ?.isNotEmpty ==
                                      true
                                  ? _accountProfile['location'] as String
                                  : 'My Account',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _textLight,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(width: compactDesktop ? 8 : 15),
                      ],
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: _primary, width: 2),
                        ),
                        child: PesoProfileAvatar(
                          radius: 20,
                          style:
                              _accountProfile['avatarStyle']?.toString() ??
                              'person',
                          photoBytes: _profilePhotoBytes,
                          photoUrl: _accountProfile['photoURL']?.toString(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: compactDesktop ? 8 : 15),
              if (_isAdministrator && widget.onSwitchToAdmin != null)
                IconButton(
                  key: const Key('jobseeker-switch-to-admin-workspace'),
                  tooltip: 'Switch to Admin workspace',
                  onPressed: widget.onSwitchToAdmin,
                  icon: const Icon(Icons.admin_panel_settings_outlined),
                  color: _primary,
                ),
              IconButton(
                icon: const Icon(Icons.logout, size: 22),
                color: Colors.redAccent,
                tooltip: 'Logout',
                onPressed: () async {
                  await _logoutAndReturnToLanding();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompactNavigation() {
    const destinations =
        <({int index, String label, IconData icon, IconData activeIcon})>[
          (
            index: 0,
            label: 'Job Feed',
            icon: Icons.work_outline_rounded,
            activeIcon: Icons.work_rounded,
          ),
          (
            index: 1,
            label: 'Profile Details',
            icon: Icons.auto_awesome_outlined,
            activeIcon: Icons.auto_awesome,
          ),
          (
            index: 5,
            label: 'Vacancies',
            icon: Icons.business_center_outlined,
            activeIcon: Icons.business_center_rounded,
          ),
          (
            index: 2,
            label: 'Outcomes',
            icon: Icons.task_alt_rounded,
            activeIcon: Icons.task_alt_rounded,
          ),
          (
            index: 3,
            label: 'Settings',
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings_rounded,
          ),
        ];
    final animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);

    Widget buildDestination(
      ({int index, String label, IconData icon, IconData activeIcon})
      destination,
    ) {
      final active = destination.index == _selectedIndex;
      final foreground = active ? context.pesoAccent : context.pesoTextMuted;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: destination.label,
          excludeSemantics: true,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key:
                  _tourTabKey(destination.index) ??
                  ValueKey<String>('jobseeker-mobile-tab-${destination.index}'),
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (_selectedIndex == destination.index) return;
                HapticFeedback.selectionClick();
                setState(() => _selectedIndex = destination.index);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Material 3 style pill behind the active icon.
                    AnimatedContainer(
                      duration: animationDuration,
                      curve: Curves.easeOutCubic,
                      width: active ? 56 : 40,
                      height: 30,
                      decoration: BoxDecoration(
                        color: active
                            ? context.pesoSoftGreen
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          PesoTokens.radiusFull,
                        ),
                      ),
                      child: Icon(
                        active ? destination.activeIcon : destination.icon,
                        size: 22,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedDefaultTextStyle(
                      duration: animationDuration,
                      curve: Curves.easeOutCubic,
                      style: TextStyle(
                        fontFamily: PesoTokens.fontFamily,
                        color: foreground,
                        fontSize: 11.5,
                        height: 1.1,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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

    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.pesoSurface,
        border: Border(top: BorderSide(color: context.pesoBorder)),
        boxShadow: context.isPesoDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0F0F2A1E),
                  blurRadius: 12,
                  offset: Offset(0, -2),
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          key: const Key('jobseeker-mobile-navigation'),
          height: 68,
          child: Row(
            children: [
              for (final destination in destinations)
                buildDestination(destination),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavTab(String title, int index) {
    final theme = Theme.of(context);
    final compactDesktop = MediaQuery.sizeOf(context).width < 1700;
    final isActive = _selectedIndex == index;
    return Padding(
      key: _tourTabKey(index),
      padding: EdgeInsets.symmetric(horizontal: compactDesktop ? 3 : 5),
      child: InkWell(
        onTap: () => setState(() => _selectedIndex = index),
        borderRadius: BorderRadius.circular(30),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : PesoTokens.durationNormal,
          padding: EdgeInsets.symmetric(
            horizontal: compactDesktop ? 4 : 22,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color: isActive
                ? theme.colorScheme.secondaryContainer
                : Colors.transparent,
            border: Border.all(
              color: isActive
                  ? theme.colorScheme.outlineVariant
                  : Colors.transparent,
            ),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            _translate(title),
            style: TextStyle(
              color: isActive
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              fontSize: compactDesktop ? 13 : 15,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountDashboardTab() => UserAccountTab(
    profile: _accountProfile,
    documents: _accountDocuments,
    onEditNsrp: () => unawaited(_editOfficialNsrp()),
    onCreateResume: () => unawaited(_openResumeBuilder()),
    onReplaceResume: () => _replacePdf('resume_upload'),
    onReviewAi: () => unawaited(_openAiProfileDetails()),
    photoBytes: _profilePhotoBytes,
    onUploadPhoto: _uploadProfilePhoto,
    onChooseAvatar: _setAvatarStyle,
    onSave: _saveAccountProfile,
    primary: _primary,
    textDark: _textDark,
    textLight: _textLight,
  );

  Widget _buildAiProfileDetailsTab() => UserAiProfileTab(
    nameController: _nameController,
    titleController: _titleController,
    bioController: _bioController,
    userSkills: _userSkills,
    aiProfileData: _aiProfileData,
    aiExtractionUnavailable: _aiUnavailable,
    sourcesSaved: widget.onboardingSourcesSaved,
    retryingAi: _retryingAi,
    onRetryAi: _retryAiExtraction,
    onSavePersonalDetails: _savePersonalEdits,
    onEditQualifications: () => _editQualifications(<String, dynamic>{}),
    resumeData: _resumeData,
    pesoFormData: _pesoFormData,
    artifacts: _profileArtifacts,
    onReplacePdf: _replacePdf,
    onSaveNsrp: _saveNsrpForm,
    onRebuildNsrp: _editOfficialNsrp,
    translate: _translate,
    primary: _primary,
    textDark: _textDark,
    textLight: _textLight,
  );

  Future<void> _contactPeso(Map<String, dynamic>? application) async {
    final jobTitle = application?['jobTitle']?.toString().trim() ?? '';
    final applicationId = application?['id']?.toString().trim() ?? '';
    final training = application?['training']?.toString().trim() ?? '';
    final isTrainingInquiry = training.isNotEmpty;
    final body = <String>[
      isTrainingInquiry
          ? 'I have a question about a recommended PESO/TESDA training course.'
          : 'I need help with my PESO JobKonek application.',
      if (jobTitle.isNotEmpty)
        '${isTrainingInquiry ? 'Career option' : 'Job'}: $jobTitle',
      if (training.isNotEmpty) 'Recommended training: $training',
      if (applicationId.isNotEmpty) 'Application reference: $applicationId',
    ].join('\n');
    final email = Uri(
      scheme: 'mailto',
      path: 'peso.rod@gmail.com',
      queryParameters: <String, String>{
        'subject': isTrainingInquiry
            ? 'PESO JobKonek training inquiry'
            : jobTitle.isEmpty
            ? 'PESO JobKonek concern'
            : 'PESO JobKonek application follow-up',
        'body': body,
      },
    );
    try {
      if (await launchUrl(email, mode: LaunchMode.externalApplication)) return;
    } catch (error) {
      debugPrint('[OUTCOMES] Could not open PESO contact email: $error');
    }
    if (!mounted) return;
    AppToast.warning(
      context,
      'Could not open your email app. Contact PESO Montalban at peso.rod@gmail.com.',
    );
  }

  Future<void> _openAiProfileDetails() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Profile details & saved sources')),
        body: _buildAiProfileDetailsTab(),
      ),
    ),
  );

  /// The job feed, also used to show a job's full details from Vacancies.
  UserJobFeedTab _buildJobFeedTab() {
    return UserJobFeedTab(
      userName: _userName,
      profilePhotoBytes: _profilePhotoBytes,
      profilePhotoUrl: _accountProfile['photoURL']?.toString(),
      avatarStyle: _accountProfile['avatarStyle']?.toString() ?? 'person',
      events: _pesoEvents,
      eventsLoading: _eventsLoading,
      eventsLoadError: _eventsLoadError,
      onRetryEvents: () => unawaited(_loadPublicEvents()),
      availableJobs: _withQualificationScores(_filteredAvailableJobs()),
      jobsLoading: _jobsLoading,
      jobLoadError: _jobLoadError,
      onRetryJobs: () => unawaited(_loadJobPostings()),
      onSeeAllVacancies: () {
        setState(() => _selectedIndex = 5);
      },
      hasMoreJobs: _nextJobPageToken != null,
      loadingMoreJobs: _loadingMoreJobs,
      onLoadMoreJobs: () => unawaited(_loadMoreJobPostings()),
      interestLabels: recognizedJobInterests(_preferredOccupation),
      preferredOccupation: _preferredOccupation,
      translatedJob:
          _jobTranslationCache['${_selectedJob?['id']}|$_selectedLanguage'],
      translationLoading: _translationPending.contains(
        '${_selectedJob?['id']}|$_selectedLanguage',
      ),
      translationFailed: _translationErrors.contains(
        '${_selectedJob?['id']}|$_selectedLanguage',
      ),
      onRetryTranslation: () =>
          unawaited(_translateSelectedJob(forceRetry: true)),
      linkedRoles: _linkedRolesForSelectedNotice(),
      onCompareRoles: _compareNoticeRoles,
      searchController: _jobSearchController,
      searchQuery: _jobSearchQuery,
      onSearchChanged: (query) {
        setState(() {
          _jobSearchQuery = query;
          _selectedJobCompany = '';
          final visible = _filteredAvailableJobs();
          _selectedJob = visible.isEmpty ? null : visible.first;
          _hasManuallySelectedJob = false;
        });
        _scheduleJobSearch();
      },
      selectedLanguage: _selectedLanguage,
      newRegistration: widget.newRegistration,
      selectedCategory: _selectedJobCategory,
      onCategoryChanged: (category) {
        final visible = _filteredAvailableJobs(category, '');
        setState(() {
          _selectedJobCategory = category;
          _selectedJobCompany = '';
          _selectedJob = visible.isEmpty ? null : visible.first;
          _hasManuallySelectedJob = false;
        });
        unawaited(_loadJobPostings());
      },
      companyOptions:
          _availableJobs
              .where(PesoJobCategories.isVisible)
              .map((job) => job['company']?.toString().trim() ?? '')
              .where((name) => name.isNotEmpty)
              .toSet()
              .toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      selectedCompany: _selectedJobCompany,
      onCompanyChanged: (company) {
        final visible = _filteredAvailableJobs(null, company);
        setState(() {
          _selectedJobCompany = company;
          _selectedJob = visible.isEmpty ? null : visible.first;
          _hasManuallySelectedJob = false;
        });
      },
      selectedJob: _selectedJob,
      onSelectJob: (job) {
        setState(() {
          _selectedJob = job;
          _hasManuallySelectedJob = true;
        });
        unawaited(_translateSelectedJob());
      },
      onEvaluateJob: _evaluateJobQualification,
      translate: _translate,
      primary: _primary,
      textDark: _textDark,
      textLight: _textLight,
    );
  }

  Widget _buildCurrentView() {
    switch (_selectedIndex) {
      case 0:
        return _buildJobFeedTab();
      case 1:
        return _buildAccountDashboardTab();
      case 2:
        return UserOutcomesTab(
          assessmentOutcomes: _assessmentOutcomes,
          showApplicationTracker: true,
          applications: _myApplications,
          applicationsLoading: _applicationsLoading,
          applicationsError: _applicationsError,
          focusedApplicationId: _focusedApplicationId,
          onRefreshApplications: () => unawaited(_loadMyApplications()),
          onSubmitReadiness: _submitReadinessApplication,
          onEditQualifications: _editQualifications,
          onEditPersonalInfo: () => setState(() => _selectedIndex = 4),
          onRecheckReadiness: _recheckSavedReadiness,
          onContactPeso: (application) => unawaited(_contactPeso(application)),
          onSendToPeso: (application) => unawaited(_sendToPeso(application)),
          submittingReportId: _submittingReportId,
          onAnswerAppeal: (report) => unawaited(_answerMrqAppeal(report)),
          appealReportId: _appealReportId,
          translate: _translate,
          primary: _primary,
          textDark: _textDark,
          textLight: _textLight,
        );
      case 3:
        return UserSettingsTab(
          selectedLanguage: _selectedLanguage,
          onLanguageChanged: (lang) {
            setState(() {
              _selectedLanguage = lang;
              _languageChosenInThisSession = true;
            });
            _persistPreferences();
            unawaited(_translateSelectedJob());
          },
          emailNotifications: _emailNotifications,
          onEmailNotificationsChanged: (val) {
            setState(() => _emailNotifications = val);
            _persistPreferences();
          },
          appNotifications: _appNotifications,
          onAppNotificationsChanged: (val) {
            setState(() => _appNotifications = val);
            _persistPreferences();
          },
          darkMode: PesoTheme.themeMode.value == ThemeMode.dark,
          themeMode: PesoTheme.themeMode.value,
          onThemeModeChanged: (mode) {
            unawaited(ThemePreferences.save(mode));
            setState(() {});
            _persistPreferences();
          },
          shareNsrpProfile: _shareNsrpProfile,
          onShareNsrpProfileChanged: (enabled) {
            setState(() => _shareNsrpProfile = enabled);
            _persistPreferences();
          },
          onChangePassword: (currentPassword, newPassword) =>
              AuthService.changePassword(
                currentPassword: currentPassword,
                newPassword: newPassword,
              ),
          onRestartResumeFlow: () => unawaited(_restartResumeNsrpFlow()),
          onContactSupport: () => unawaited(_contactPeso(null)),
          onLogout: () => unawaited(_logoutAndReturnToLanding()),
          translate: _translate,
          primary: _primary,
          textDark: _textDark,
          textLight: _textLight,
        );
      case 4:
        return _buildAccountDashboardTab();
      case 5:
        // Keeps a details pop-up opened from Vacancies in sync with translations.
        publishJobFeedForDialogs(_buildJobFeedTab());
        return UserVacanciesTab(
          jobs: _availableJobs
              .where(PesoJobCategories.isVisible)
              .toList(growable: false),
          jobsLoading: _jobsLoading,
          jobLoadError: _jobLoadError,
          onRetryJobs: () => unawaited(_loadJobPostings()),
          // Full details open in a pop-up; the user stays on Vacancies
          // instead of being moved to the matched job feed.
          onOpenJob: (job) {
            setState(() {
              _selectedJob = job;
              _hasManuallySelectedJob = true;
            });
            unawaited(_translateSelectedJob());
            unawaited(_buildJobFeedTab().showJobDetails(context, job));
          },
        );
      default:
        return const Center(child: Text('View not found'));
    }
  }

  /// A readiness preview is private; submission requires a separate consent.
  /// No rule-based score is sent or used to disqualify job seekers.
  Future<void> _submitReadinessApplication(Map<String, dynamic> report) async {
    if (_submittingReportId != null || report['applicationSubmitted'] == true) {
      return;
    }
    // MRQ is collected only AFTER the saved-profile AI evaluation, when the
    // applicant explicitly chooses to continue or submit an application.
    // Its answers are PESO screening information, not training/scoring input.
    final jobId = report['jobId']?.toString() ?? '';
    final title = report['job']?.toString() ?? '';
    final company = report['company']?.toString() ?? '';
    final candidates = _availableJobs.where((job) {
      if (jobId.isNotEmpty && job['id']?.toString() == jobId) return true;
      return job['title']?.toString() == title &&
          job['company']?.toString() == company;
    }).toList();
    if (candidates.isEmpty) {
      AppToast.info(
        context,
        'This job is no longer in the active feed. Check the latest openings before applying.',
      );
      return;
    }
    if (candidates.first['isHistoricalListing'] == true) {
      AppToast.info(
        context,
        'This historical PESO listing is for reference only. Confirm current availability with PESO Montalban before applying.',
      );
      return;
    }
    var answers = report['answers'];
    if (answers is! Map || answers.length < 10) {
      final screening = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: true,
        builder: (_) =>
            JobReadinessDialog(job: candidates.first, primary: _primary),
      );
      if (!mounted || screening == null) return;
      final responses = screening['answers'];
      if (responses is! Map || responses.length < 10) {
        AppToast.warning(
          context,
          'Complete all 10 PESO application questions.',
        );
        return;
      }
      setState(() {
        report['answers'] = Map<String, String>.from(responses);
        report['questionnaireStatus'] = 'completed';
        // Keep self-reported MRQ guidance separate from model evidence.
        report['mrqGuidance'] = <String, dynamic>{
          'strengths': screening['strengths'],
          'improvements': screening['improvements'],
          'nextSteps': screening['nextSteps'],
        };
      });
      // Save to the applicant's authenticated outcomes even if they later
      // decide not to submit the separate PESO job application.
      await _persistOutcomes();
      if (!mounted) return;
      answers = report['answers'];
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Apply for this job?'),
        content: const Text(
          'Your screening answers and the selected job will be saved to your JobKonek account. '
          'The IT Admin includes saved applications in the report sent to PESO Montalban for review. '
          'This is optional; the readiness report itself is not an application. '
          'Applying does not guarantee an interview or an offer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save my application'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;

    final requestId = report['createdAt']?.toString() ?? title;
    setState(() => _submittingReportId = requestId);
    try {
      final applicationResponse = await PesoApiClient.submitJobApplication(
        job: <String, dynamic>{...candidates.first, 'match': null},
        answers: Map<String, dynamic>.from(answers),
      );
      if (!mounted) return;
      final application = applicationResponse['application'];
      if (application is! Map) {
        throw StateError('The PESO API did not confirm the submission.');
      }
      setState(() {
        report['applicationSubmitted'] = true;
        report['applicationId'] = application['id']?.toString() ?? '';
        report['applicationStatus'] =
            application['status']?.toString() ?? 'submitted';
        report['submittedAt'] = application['submittedAt'];
      });
      await _persistOutcomes();
      unawaited(_loadMyApplications());
      final appId = application['id']?.toString() ?? '';
      if (!mounted) return;
      final openTracker = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Color(0xFF218352)),
              SizedBox(width: 10),
              Expanded(child: Text('Application saved')),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nai-save na ang application mo. Hindi pa ito hiring decision.'),
              SizedBox(height: 12),
              Text('Ano ang susunod:', style: TextStyle(fontWeight: FontWeight.w700)),
              SizedBox(height: 6),
              Text('1. Buksan ang Outcomes > Application Tracker para makita ang status.'),
              Text('2. Hintayin ang update/report ng PESO Montalban.'),
              Text('3. Panatilihing active ang phone/email mo.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Open Tracker'),
            ),
          ],
        ),
      );
      if (openTracker == true && mounted) {
        setState(() {
          _selectedIndex = 2;
          if (appId.isNotEmpty) _focusedApplicationId = appId;
        });
      }
    } catch (error) {
      if (mounted) {
        AppToast.error(
          context,
          error is PesoApiException
              ? error.message
              : 'Your application was not confirmed. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submittingReportId = null);
    }
  }

  Future<void> _compareNoticeRoles(List<Map<String, dynamic>> roles) async {
    final notice = _selectedJob;
    if (notice == null || notice['aiListingKind'] != 'notice') return;
    final noticeId = notice['id']?.toString() ?? '';
    final permittedIds = _linkedRolesForSelectedNotice()
        .map((role) => role['id']?.toString() ?? '')
        .toSet();
    final roleIds = roles.map((role) => role['id']?.toString() ?? '').toList();
    if (noticeId.isEmpty ||
        roleIds.length < 2 ||
        roleIds.length > 6 ||
        roleIds.toSet().length != roleIds.length ||
        roleIds.any((id) => id.isEmpty || !permittedIds.contains(id))) {
      AppToast.warning(
        context,
        'Choose two to six positions from this hiring notice.',
      );
      return;
    }
    final overlay = OverlayEntry(
      builder: (_) => const JobMatchProgressOverlay(
        jobTitle: 'Comparing individually selected roles',
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(overlay);
    Map<String, dynamic>? result;
    try {
      result = await PesoApiClient.compareNoticeRoles(
        noticeId: noticeId,
        jobIds: roleIds,
      );
    } on PesoApiException catch (error) {
      if (mounted) AppToast.warning(context, error.message);
    } catch (_) {
      if (mounted) {
        AppToast.warning(
          context,
          'Role comparison is unavailable. You can still evaluate or apply for an individual position.',
        );
      }
    } finally {
      overlay.remove();
      overlay.dispose();
    }
    if (!mounted || result == null) return;
    final reported = result['results'];
    final matchedIds = reported is List
        ? reported
              .whereType<Map>()
              .map((row) => row['jobId']?.toString())
              .toSet()
        : <String?>{};
    if (result['status'] != 'ready' ||
        !roleIds.every((id) => matchedIds.contains(id))) {
      AppToast.warning(
        context,
        'The model could not verify every selected position. Individual applications remain available.',
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => NoticeRoleComparisonDialog(
        roles: roles,
        result: result!,
        onEvaluate: (role) {
          Navigator.of(dialogContext).pop();
          if (mounted) {
            unawaited(_evaluateJobQualification(role));
          }
        },
      ),
    );
  }

  Future<void> _evaluateJobQualification(Map<String, dynamic> job) async {
    // Evaluate using previously verified NSRP/resume evidence: no MRQ yet.
    final report = buildJobReadinessReport(job, const <String, String>{});
    report['questionnaireStatus'] = 'not_started';
    await _runJobMatch(report, job);
    if (!mounted) return;
    setState(() => _assessmentOutcomes.insert(0, report));
    await _persistOutcomes();
    if (!mounted) return;
    await _showJobEvaluationResult(report);
  }

  Future<void> _showJobEvaluationResult(Map<String, dynamic> report) async {
    if (!mounted) return;
    final jobId = report['jobId']?.toString() ?? '';
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => JobEvaluationResultDialog(
        report: report,
        loadFeedback: report['aiMatchingStatus'] == 'ready' && jobId.isNotEmpty
            ? () => PesoApiClient.explainJobMatch(jobId: jobId)
            : null,
      ),
    );
    if (!mounted) return;
    // Any explanation is saved with Outcomes, but Go evidence and its score
    // remain unchanged. The popup itself never sends an application.
    await _persistOutcomes();
    if (!mounted) return;
    if (choice != null && choice.startsWith('job:')) {
      final targetId = choice.substring(4);
      final candidates = _availableJobs
          .where((job) => job['id']?.toString() == targetId)
          .toList();
      if (candidates.isNotEmpty) {
        setState(() {
          _selectedJob = candidates.first;
          _hasManuallySelectedJob = true;
          _selectedIndex = 0;
        });
        AppToast.info(
          context,
          'Related job selected. Review its details before evaluating or applying.',
        );
        return;
      }
    }
    setState(() => _selectedIndex = 2);
    if (choice == 'apply') {
      await _submitReadinessApplication(report);
    }
  }

  Future<void> _runJobMatch(
    Map<String, dynamic> report,
    Map<String, dynamic> job,
  ) async {
    // Older model evidence must never linger after a profile correction.
    report.remove('modelMatch');
    report.remove('modelVersion');
    report.remove('jobFeedback');
    report.remove('aiMatchingProblem');
    final oldReviewNotes = (report['modelReviewNotes'] as List?) ?? const [];
    if (report['nextSteps'] is List) {
      report['nextSteps'] = (report['nextSteps'] as List)
          .where((item) => !oldReviewNotes.contains(item))
          .toList();
    }
    report.remove('modelReviewNotes');
    report.remove('actionPlan');
    for (final key in ['strengths', 'improvements']) {
      if (report[key] is List) {
        report[key] = (report[key] as List).where((item) {
          final text = item.toString();
          return !text.startsWith('Relevant skill: ') &&
              !text.startsWith('Role-related skill you listed: ') &&
              !text.startsWith('Optional skill area to explore: ') &&
              !text.startsWith('Requirement to review: ');
        }).toList();
      }
    }
    final jobId = job['id']?.toString() ?? '';
    if (job['aiListingKind']?.toString().toLowerCase() == 'notice') {
      // A compilation notice is not an individual job. Do not suggest
      // that the trained model scored it, but keep the PESO application open.
      report['aiMatchingStatus'] = 'notice';
    } else if (jobId.isEmpty) {
      // Never request all jobs and accidentally display another role's score.
      report['aiMatchingStatus'] = 'missing_job';
    } else {
      final progress = OverlayEntry(
        builder: (_) => JobMatchProgressOverlay(
          jobTitle: job['title']?.toString() ?? 'Selected job',
        ),
      );
      final clock = Stopwatch()..start();
      Overlay.of(context, rootOverlay: true).insert(progress);
      try {
        final result = await PesoApiClient.evaluateJobMatch(jobId: jobId);
        final entries = result['results'];
        Map<String, dynamic>? match;
        if (entries is List) {
          for (final entry in entries) {
            if (entry is Map && entry['jobId']?.toString() == jobId) {
              match = Map<String, dynamic>.from(entry);
              break;
            }
          }
        }
        if (result['status'] == 'ready' &&
            match != null &&
            match['score'] is num) {
          report['modelMatch'] = match;
          report['modelVersion'] = result['modelVersion'];
          report['aiMatchingStatus'] = 'ready';
          final assessmentBasis = match['assessmentBasis']?.toString() ?? '';
          final titleCluesOnly =
              assessmentBasis == 'job_title_clues_only' ||
              assessmentBasis == 'occupation_category_clues_only';
          report['message'] = titleCluesOnly
              ? 'PESO Mini-AI compared the occupation fields extracted from your NSRP form and resume with this job category. Employer-specific requirements were not verified, so no qualification score is displayed. These are optional career suggestions, not hiring requirements.'
              : assessmentBasis == 'job_details_unverified'
              ? 'PESO Mini-AI checked this selected role and your saved background. The posting does not yet contain enough role-attributed requirements to justify a numerical alignment score. Review your questionnaire guidance and ask PESO for the actual job qualifications.'
              : 'PESO Mini-AI compared your source-supported career categories with this job. A numeric result reflects broad occupational similarity only; any actual employer requirements are displayed separately for human verification. It is not a hiring decision or employment probability.';
          report['strengths'] = [
            ...((report['strengths'] as List?) ?? <dynamic>[]),
            ...((match['matchedSkills'] as List?) ?? <dynamic>[]).map(
              (item) =>
                  'Relevant skill: ${item.toString().replaceAll('_', ' ')}',
            ),
            if (titleCluesOnly)
              ...((match['matchedTitleClues'] as List?) ?? <dynamic>[]).map(
                (item) =>
                    'Role-related skill you listed: ${item.toString().replaceAll('_', ' ')} (job-title clue only)',
              ),
          ];
          report['improvements'] = [
            ...((report['improvements'] as List?) ?? <dynamic>[]),
            ...((match['missingMandatory'] as List?) ?? <dynamic>[]).map(
              (item) => 'Requirement to review: $item',
            ),
            if (titleCluesOnly)
              ...((match['skillsToExplore'] as List?) ?? <dynamic>[]).map(
                (item) =>
                    'Optional skill area to explore: ${item.toString().replaceAll('_', ' ')} (not an employer requirement)',
              ),
          ];
          final reviewNotes = ((match['needsReview'] as List?) ?? <dynamic>[])
              .map((item) => item.toString())
              .toList();
          report['modelReviewNotes'] = reviewNotes;
          report['nextSteps'] = [
            ...((report['nextSteps'] as List?) ?? <dynamic>[]),
            ...reviewNotes,
          ];
        } else {
          report['aiMatchingStatus'] = result['status'] == 'ready'
              ? 'incomplete'
              : result['status']?.toString() ?? 'unavailable';
        }
      } on PesoApiException catch (error) {
        report['aiMatchingStatus'] = 'unavailable';
        report['aiMatchingProblem'] =
            error.code; // Safe code, never resume PII.
      } catch (_) {
        report['aiMatchingStatus'] = 'unavailable';
      } finally {
        // Let users actually see that a request happened, even when it is fast.
        // This is an indeterminate spinner, never fabricated progress or scoring.
        final remaining = const Duration(milliseconds: 400) - clock.elapsed;
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
        progress.remove();
        progress.dispose();
      }
    }
  }

  Future<void> _editQualifications(Map<String, dynamic> report) async {
    if (!mounted) return;
    await showDialog<bool>(
      context: context,
      builder: (_) => UserQualificationsEditor(
        pesoFormData: _pesoFormData,
        resumeData: _resumeData,
        accountProfile: _accountProfile,
        onSave: (updated) async {
          // The authenticated API persists only this user's editable source.
          // Do not overwrite account identity, AI facts, or the original PDFs.
          final safeEvidence = buildOnboardingAiEvidence(
            resumeData: _resumeData,
            pesoFormData: updated,
          );
          await AuthService.saveOnboardingData(
            pesoFormData: updated,
            onboardingText: safeEvidence,
          );
          if (!mounted) return;
          setState(() {
            _pesoFormData = updated;
            _accountProfile = {..._accountProfile, 'pesoFormData': updated};
            markReadinessReportsForRecheck(
              _assessmentOutcomes,
              reason: 'Your applicant-owned NSRP details have been updated.',
            );
          });
          await _persistOutcomes();
        },
      ),
    );
  }

  Future<void> _recheckSavedReadiness(Map<String, dynamic> report) async {
    final jobId = report['jobId']?.toString() ?? '';
    final matches = _availableJobs
        .where((item) => item['id']?.toString() == jobId)
        .toList();
    if (jobId.isEmpty || matches.isEmpty) {
      if (mounted) {
        AppToast.info(
          context,
          'This job is not currently available for an AI recheck. You can still contact PESO.',
        );
      }
      return;
    }
    final job = matches.first;
    if (job['isHistoricalListing'] == true) {
      AppToast.info(
        context,
        'This historical PESO listing is for reference only. Current availability is not confirmed.',
      );
      return;
    }
    await _runJobMatch(report, job);
    if (!mounted) return;
    if (qualificationStageFor(report) == QualificationStage.actionPlan) {
      report['actionPlan'] = buildQualificationActionPlan(
        report,
        feedback: await _feedbackForActionPlan(report, jobId),
      );
    }
    if (!mounted) return;
    setState(() => _selectedIndex = 2);
    await _persistOutcomes();
    if (!mounted) return;
    await _showJobEvaluationResult(report);
  }

  String _translate(String text) {
    if (_selectedLanguage == 'English') return text;
    final Map<String, Map<String, String>> dictionary = {
      'Resume & NSRP Details': {
        'Tagalog': 'Mga Detalye ng Resume at NSRP',
        'Taglish': 'Resume & NSRP Details',
      },
      'Job Feed': {'Tagalog': 'Lokal na Trabaho', 'Taglish': 'Job Feed'},
      'Welcome back, ${_userName.split(" ")[0]}!': {
        'Tagalog': 'Maligayang pagbabalik, ${_userName.split(" ")[0]}!',
        'Taglish': 'Welcome back, ${_userName.split(" ")[0]}!',
      },
      'Discover your top AI-matched opportunities based on your extracted skills.':
          {
            'Tagalog': 'Tuklasin ang iyong mga nangungunang AI-matched na trabaho mula sa iyong skills.',
            'Taglish':
                'Discover your top AI-matched roles based on your skills.',
          },
      'Outcomes & Action Plans': {
        'Tagalog': 'Mga Resulta at Plano',
        'Taglish': 'Qualification Results & Plans',
      },
      'Account Settings': {
        'Tagalog': 'Mga Setting ng Account',
        'Taglish': 'Account Settings',
      },
    };
    if (dictionary.containsKey(text)) {
      return dictionary[text]![_selectedLanguage] ?? text;
    }
    return text;
  }

  Widget _buildLogoutOverlay() {
    return Positioned.fill(
      child: RepaintBoundary(
        child: Container(
          color: Colors.black.withValues(alpha: 0.3),
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(50),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 40,
                    offset: const Offset(0, 20),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: _primary, strokeWidth: 4),
                  const SizedBox(height: 30),
                  Text(
                    _translate('Securing session...'),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: _textDark,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _translate('Safely logging you out of JobKonek.'),
                    style: TextStyle(color: _textLight, fontSize: 16),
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
