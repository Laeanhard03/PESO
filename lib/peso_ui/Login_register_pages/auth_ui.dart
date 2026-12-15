import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:video_player/video_player.dart';

import '../../peso_logic/registration_identity_merge.dart';
import '../../peso_services/applicant_draft_service.dart';
import '../../peso_services/registration_draft_scope.dart';

import '../../peso_services/app_install_mode.dart';
import '../../peso_services/app_toast.dart';
import '../../peso_services/auth_service.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/profile_artifact_service.dart';
import '../../peso_services/peso_role_policy.dart';

import 'package:file_picker/file_picker.dart';

import '../../peso_models/profile_artifact.dart';

// UI Imports from other directories
import '../Landingpage/landingpage_ui.dart';
import '../Reusable_Designs/reusable_ui.dart';
import '../Reusable_Designs/pesoform_ui.dart';
import '../Reusable_Designs/resumebuilder_ui.dart';
import '../Reusable_Designs/ai_processing_ui.dart';
import '../Reusable_Designs/resume_ai_autofill.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

// Sibling UI Imports
import 'login_ui.dart';
import 'register_ui.dart';
import 'privacy_notice.dart';
import '../../peso_services/workspace_mode_navigation.dart';
import '../User/user_profile_avatar.dart';

/// Address fields used after email verification; selecting a barangay alone
/// does not verify residency.
class RegistrationResidencyFields extends StatelessWidget {
  const RegistrationResidencyFields({
    super.key,
    required this.barangay,
    required this.addressController,
    required this.enabled,
    required this.onBarangayChanged,
  });

  final String? barangay;
  final TextEditingController addressController;
  final bool enabled;
  final ValueChanged<String?> onBarangayChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<String>(
        key: const Key('registration-residency-barangay'),
        initialValue: barangay,
        isExpanded: true,
        decoration: pesoInputDecoration(
          context,
          label: 'Barangay (required)',
          icon: Icons.location_city_outlined,
        ),
        items: [
          for (final name in pesoRegistrationBarangays)
            DropdownMenuItem(value: name, child: Text(name)),
        ],
        onChanged: enabled ? onBarangayChanged : null,
      ),
      const SizedBox(height: 8),
      Text(
        'Your barangay in Montalban, Rizal. Selecting a barangay does not verify residency.',
        style: PesoType.caption(context),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('registration-residency-address'),
        controller: addressController,
        enabled: enabled,
        minLines: 2,
        maxLines: 3,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        decoration: pesoInputDecoration(
          context,
          label: 'Full address',
          icon: Icons.home_outlined,
          hintText: 'House number, street, subdivision or sitio',
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Municipality: Rodriguez (Montalban), Rizal',
        style: PesoType.caption(context),
      ),
    ],
  );
}

enum AuthView { login, register, emailVerification, residency, onboarding }

class AuthPage extends StatefulWidget {
  final bool initialIsLogin;
  final bool resumePendingVerification;

  /// When true, the auth flow is rendered as a compact card for a modal popup
  /// on the public site instead of a full page (no site nav, footer or video).
  final bool embedded;

  /// Called when the popup's close button is pressed. Defaults to popping the
  /// current route.
  final VoidCallback? onClose;

  const AuthPage({
    super.key,
    this.initialIsLogin = true,
    this.resumePendingVerification = false,
    this.embedded = false,
    this.onClose,
  });

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  bool _isScrolled = false;
  late AuthView _currentView;

  String _selectedResumeType = 'upload'; // 'upload' or 'build'
  // True while "Continue" opens the file picker or the next step, so a
  // second tap cannot start the same flow twice.
  bool _onboardingBusy = false;
  bool _isCapturingResume = false;

  bool get _supportsResumeCamera =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Values captured by the register form (or resolved from the signed-in
  /// account) that the resume builder, ChatGPT resume reader, and NSRP form
  /// must inherit.
  Map<String, String> _registrationIdentity = const <String, String>{};
  RegistrationVerificationRequest? _verificationRequest;
  bool _verificationForRegistration = false;
  String _verificationEmail = '';
  bool _verificationBusy = false;
  String? _verificationError;
  Timer? _verificationPollTimer;
  Duration _verificationCooldownRemaining = Duration.zero;
  Timer? _verificationCooldownTimer;
  bool _verificationEmailSent = false;
  String? _verificationEmailError;
  bool _sendingVerification = false;
  final TextEditingController _residencyAddressController =
      TextEditingController();
  String? _residencyBarangay;
  bool _savingResidency = false;
  String? _residencyError;
  // Firebase limits how often a verification email can be sent.
  DateTime? _lastVerificationSentAt;
  static const _verificationResendWait = Duration(seconds: 60);
  static const _verificationPollInterval = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentView = widget.resumePendingVerification
        ? AuthView.emailVerification
        : (widget.initialIsLogin ? AuthView.login : AuthView.register);
    if (widget.resumePendingVerification) {
      _verificationEmail = FirebaseAuth.instance.currentUser?.email ?? '';
      _verificationForRegistration = false;
      // Nothing was sent yet on this screen: send a fresh link now.
      _verificationEmailSent = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startVerificationMonitoring(checkImmediately: false);
        unawaited(_prepareVerificationEmail());
      });
    }

    _scrollController.addListener(() {
      if (_scrollController.offset > 50 && !_isScrolled) {
        setState(() => _isScrolled = true);
      } else if (_scrollController.offset <= 50 && _isScrolled) {
        setState(() => _isScrolled = false);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _verificationPollTimer?.cancel();
    _verificationCooldownTimer?.cancel();
    _residencyAddressController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _currentView == AuthView.emailVerification) {
      unawaited(_checkEmailVerificationAutomatically());
    }
  }

  void _startVerificationMonitoring({bool checkImmediately = true}) {
    _verificationPollTimer?.cancel();
    _verificationPollTimer = Timer.periodic(_verificationPollInterval, (_) {
      if (!mounted ||
          _currentView != AuthView.emailVerification ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      unawaited(_checkEmailVerificationAutomatically());
    });
    if (checkImmediately) {
      unawaited(_checkEmailVerificationAutomatically());
    }
  }

  void _stopVerificationMonitoring() {
    _verificationPollTimer?.cancel();
    _verificationPollTimer = null;
  }

  Map<String, dynamic> _asStringMap(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  String _aiTextFromPayload(Map<String, dynamic> payload) =>
      (payload['aiText'] ?? payload['data'] ?? '').toString().trim();

  String _mimeTypeForExtension(String extension) {
    switch (extension.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'bmp':
        return 'image/bmp';
      case 'gif':
        return 'image/gif';
      case 'pdf':
      default:
        return 'application/pdf';
    }
  }

  String? _mimeTypeFromBytes(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    if (bytes.length >= 6) {
      final header = String.fromCharCodes(bytes.sublist(0, 6));
      if (header == 'GIF87a' || header == 'GIF89a') return 'image/gif';
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4d) {
      return 'image/bmp';
    }
    if (bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2d) {
      return 'application/pdf';
    }
    return null;
  }

  /// Stores the original owner-scoped resume bytes before the non-persisting
  /// local extraction preview. Returns false when the upload did not go through.
  Future<String?> _storeUploadedResume(ProfileArtifactInput uploaded) async {
    try {
      final stored = await ProfileArtifactService.saveArtifacts([uploaded]);
      final artifactId = stored.records.length == 1
          ? stored.records.single['id']?.toString().trim() ?? ''
          : '';
      if (stored.warnings.isEmpty && artifactId.isNotEmpty) return artifactId;
    } catch (error) {
      debugPrint('[ONBOARDING] Resume upload unavailable ($error).');
    }
    if (mounted) {
      AppToast.warning(
        context,
        'Your resume could not be uploaded yet. Continue with NSRP and retry the resume when online.',
      );
    }
    return null;
  }

  /// Resume-extracted names and contacts are unverified suggestions.
  /// Registered identity takes precedence; only missing fields may be proposed
  /// for the applicant to review on the editable NSRP form.
  Map<String, String> _nsrpIdentityFromExtraction(
    Map<String, dynamic> extracted,
    Map<String, String> base,
  ) {
    return mergeResumeIdentityForNsrp(base, extracted);
  }

  Future<void> _completeOnboarding() async {
    if (_onboardingBusy) return;
    setState(() => _onboardingBusy = true);
    try {
      await _runOnboardingStep();
    } finally {
      if (mounted) setState(() => _onboardingBusy = false);
    }
  }

  /// Checks the picked resume before anything is uploaded or read on the PESO server.
  /// Returns a message for the applicant, or null when the file is usable.
  String? _resumeFileProblem(PlatformFile file) {
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      return 'That file is empty or could not be opened. Choose another file.';
    }
    if (bytes.length > ProfileArtifactService.maxArtifactBytes) {
      return 'That file is too large. Choose a PDF or supported image under 20 MB.';
    }
    if (_mimeTypeFromBytes(bytes) == null) {
      return 'That file is not a supported PDF or image (it may be damaged). Choose a PDF, JPG, PNG, WebP, BMP, or GIF.';
    }
    return null;
  }

  Future<void> _runOnboardingStep() async {
    final navigator = Navigator.of(context);
    // Open the file picker FIRST, while the tap is still "fresh". Browsers
    // only open a file chooser right after a tap; waiting for the network
    // first (the identity lookup below) made the first tap do nothing, so
    // applicants had to tap "Continue" again.
    PlatformFile? pickedResume;
    if (_selectedResumeType == 'upload') {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      pickedResume = result.files.single;
      final problem = _resumeFileProblem(pickedResume);
      if (problem != null) {
        if (mounted) AppToast.warning(context, problem);
        return;
      }
    }
    final identity = await _resolveRegistrationIdentity();
    if (!mounted) return;
    if (_selectedResumeType == 'build') {
      final artifacts = <ProfileArtifactInput>[];
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (builderContext) => ResumeBuilderWizard(
            initialValues: identity,
            onComplete: (builderPayload) {
              final resumeData = _asStringMap(builderPayload['resumeData']);
              final resumeText = _aiTextFromPayload(builderPayload);
              final resumeArtifact = ProfileArtifactInput.fromBridgePayload(
                builderPayload['artifact'],
              );
              if (resumeArtifact != null) artifacts.add(resumeArtifact);
              unawaited(
                _continueAfterBuiltResume(
                  builderContext: builderContext,
                  navigator: navigator,
                  identity: identity,
                  artifacts: artifacts,
                  resumeData: resumeData,
                  resumeText: resumeText,
                ),
              );
            },
          ),
        ),
      );
    } else if (pickedResume != null) {
      await _continueWithUploadedResume(
        navigator: navigator,
        identity: identity,
        platformFile: pickedResume,
      );
    }
  }

  String? _imageMimeTypeFromBytes(Uint8List bytes) {
    final mimeType = _mimeTypeFromBytes(bytes);
    return mimeType?.startsWith('image/') == true ? mimeType : null;
  }

  Future<void> _captureResumeAndContinue() async {
    if (_isCapturingResume || _onboardingBusy) return;
    setState(() => _isCapturingResume = true);
    try {
      final bytes = await showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _ResumeCameraCaptureDialog(),
      );
      if (!mounted || bytes == null) return;
      if (bytes.isEmpty ||
          bytes.length > ProfileArtifactService.maxArtifactBytes) {
        AppToast.warning(
          context,
          'The captured image must be no larger than 20 MB. Please retake it or choose a smaller image.',
        );
        return;
      }
      final mimeType = _imageMimeTypeFromBytes(bytes);
      if (mimeType == null) {
        AppToast.warning(
          context,
          'The camera returned an unsupported image. Please capture a JPG or PNG photo.',
        );
        return;
      }
      final extension = mimeType == 'image/png' ? 'png' : 'jpg';
      final identity = await _resolveRegistrationIdentity();
      if (!mounted) return;
      final fileName = 'resume-camera.$extension';
      await _continueWithUploadedResume(
        navigator: Navigator.of(context),
        identity: identity,
        platformFile: PlatformFile(
          name: fileName,
          size: bytes.length,
          bytes: bytes,
        ),
      );
    } catch (error) {
      if (mounted) {
        AppToast.warning(
          context,
          'The camera could not capture your resume. Check camera permission or choose an image/PDF from your device. ($error)',
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturingResume = false);
    }
  }

  /// Resume builder finished: with consent, the PESO server reads the resume
  /// text and its findings pre-fill the NSRP form.
  Future<void> _continueAfterBuiltResume({
    required BuildContext builderContext,
    required NavigatorState navigator,
    required Map<String, String> identity,
    required List<ProfileArtifactInput> artifacts,
    required Map<String, dynamic> resumeData,
    required String resumeText,
  }) async {
    final read = await readResumeForNsrpAutofill(
      builderContext,
      rawText: resumeText.isEmpty ? '' : '--- RESUME BUILDER ---\n$resumeText',
      source: 'resume_builder',
      profileWillBeSaved: true,
    );
    // Declined consent: the resume text is not processed for suggestions later either.
    final aiResumeText = read.consented ? resumeText : '';
    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (context) => PesoRegistrationWizard(
          initialValues: identity,
          aiAutofill: read.autofill,
          verifiedResumeSex: consentedResumeSex(
            resumeText,
            processingAllowed: read.consented,
          ),
          // Education/experience/skills were just answered in the
          // resume builder; do not ask for them again.
          knownEssentials: _asStringMap(resumeData['applicantEssentials']),
          onComplete: (pesoPayload) {
            final pesoFormData = _asStringMap(pesoPayload['formData']);
            final pesoText = _aiTextFromPayload(pesoPayload);
            final pesoArtifact = ProfileArtifactInput.fromBridgePayload(
              pesoPayload['artifact'],
            );
            if (pesoArtifact != null) artifacts.add(pesoArtifact);

            final supplementalText = <String>[
              if (aiResumeText.isNotEmpty)
                '--- RESUME BUILDER ---\n$aiResumeText',
              if (pesoText.isNotEmpty)
                '--- NSRP FORM (sensitive ID numbers removed) ---\n$pesoText',
            ].join('\n\n');

            navigator.pushReplacement(
              MaterialPageRoute(
                builder: (context) => AIProcessingScreen(
                  artifacts: List<ProfileArtifactInput>.unmodifiable(artifacts),
                  rawTextData: supplementalText,
                  resumeData: resumeData,
                  pesoFormData: pesoFormData,
                  profileProcessingConsented: read.consented,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Uploaded resume: with consent, the PESO server reads the file and its findings
  /// pre-fill the NSRP form.
  Future<void> _continueWithUploadedResume({
    required NavigatorState navigator,
    required Map<String, String> identity,
    required PlatformFile platformFile,
  }) async {
    final nameParts = platformFile.name.split('.');
    final extension =
        (platformFile.extension ??
                (nameParts.length > 1 ? nameParts.last : 'pdf'))
            .toLowerCase();
    final mimeType =
        _mimeTypeFromBytes(platformFile.bytes!) ??
        _mimeTypeForExtension(extension);
    final uploaded = ProfileArtifactInput(
      fileName: platformFile.name,
      category: 'resume_upload',
      mimeType: mimeType,
      bytes: platformFile.bytes!,
    );

    // With the applicant's consent (RA 10173), ask the hosted ChatGPT worker
    // to read the uploaded resume and turn what it found into
    // suggestions for the NSRP form. Nothing is saved to the profile yet.
    var uploadedArtifactId = '';
    final read = await readResumeForNsrpAutofill(
      context,
      artifacts: <ProfileArtifactInput>[uploaded],
      source: 'resume_upload',
      profileWillBeSaved: true,
      prepareArtifacts: () async {
        final artifactId = await _storeUploadedResume(uploaded);
        if (artifactId == null) return null;
        uploadedArtifactId = artifactId;
        return <ProfileArtifactInput>[
          uploaded.withStoredArtifactId(artifactId),
        ];
      },
    );
    if (!mounted) return;
    // Declined consent: the file remains saved, but is excluded from extraction.
    final storedResume = uploadedArtifactId.isEmpty
        ? uploaded
        : uploaded.withStoredArtifactId(uploadedArtifactId);
    final artifacts = <ProfileArtifactInput>[
      read.consented
          ? storedResume
          : storedResume.withoutProfileProcessingConsent(),
    ];
    final extractedProfile = read.extracted;
    final nsrpIdentity = _nsrpIdentityFromExtraction(
      extractedProfile,
      identity,
    );

    if (mounted) {
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (context) => PesoRegistrationWizard(
            initialValues: nsrpIdentity,
            aiAutofill: read.autofill,
            verifiedResumeSex: verifiedResumeSex(extractedProfile),
            onComplete: (pesoPayload) {
              final pesoFormData = _asStringMap(pesoPayload['formData']);
              final pesoText = _aiTextFromPayload(pesoPayload);
              final pesoArtifact = ProfileArtifactInput.fromBridgePayload(
                pesoPayload['artifact'],
              );
              if (pesoArtifact != null) artifacts.add(pesoArtifact);

              navigator.pushReplacement(
                MaterialPageRoute(
                  builder: (context) => AIProcessingScreen(
                    artifacts: List<ProfileArtifactInput>.unmodifiable(
                      artifacts,
                    ),
                    rawTextData: pesoText,
                    resumeData: <String, dynamic>{
                      'documentType': 'Uploaded Resume',
                      'fileName': platformFile.name,
                      'fileExtension': extension,
                    },
                    pesoFormData: pesoFormData,
                    profileProcessingConsented: read.consented,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
  }

  void _requireRegistrationVerification(
    RegistrationVerificationRequest request,
  ) {
    setState(() {
      _verificationRequest = request;
      _registrationIdentity = request.identity;
      _verificationEmail = request.identity['email'] ?? '';
      _verificationForRegistration = true;
      _verificationEmailSent = request.verificationEmailSent;
      _verificationEmailError = request.verificationEmailError;
      _verificationError = null;
      _currentView = AuthView.emailVerification;
    });
    _startVerificationMonitoring();
    unawaited(_refreshVerificationCooldown());
  }

  void _requireLoginVerification(String email) {
    setState(() {
      _verificationRequest = null;
      _verificationEmail = email;
      _verificationForRegistration = false;
      _verificationEmailSent = false;
      _verificationEmailError = null;
      _verificationError = null;
      _currentView = AuthView.emailVerification;
    });
    _startVerificationMonitoring(checkImmediately: false);
    // Signing in with an unverified address used to show this screen without
    // sending anything. Send the link right away.
    unawaited(_prepareVerificationEmail());
  }

  void _requireRegistrationResidency(RegistrationVerificationRequest request) {
    setState(() {
      _verificationRequest = request;
      _registrationIdentity = request.identity;
      _verificationEmail = request.identity['email'] ?? '';
      _verificationForRegistration = true;
      _residencyBarangay = request.identity['barangay'];
      _residencyAddressController.text = request.identity['address'] ?? '';
      _residencyError = null;
      _verificationError = null;
      _currentView = AuthView.residency;
    });
    _stopVerificationMonitoring();
  }

  Future<void> _prepareVerificationEmail() async {
    await _checkEmailVerificationAutomatically();
    if (!mounted || _currentView != AuthView.emailVerification) return;
    await _refreshVerificationCooldown();
    if (mounted &&
        !_verificationEmailSent &&
        _verificationCooldownRemaining <= Duration.zero) {
      await _resendVerificationEmail(automatic: true);
    }
  }

  Future<void> _refreshVerificationCooldown() async {
    Duration remaining;
    try {
      remaining = await AuthService.emailVerificationResendCooldownRemaining();
    } catch (_) {
      remaining = Duration.zero;
    }
    final last = _lastVerificationSentAt;
    if (last != null) {
      final localRemaining =
          _verificationResendWait - DateTime.now().difference(last);
      if (localRemaining > remaining) remaining = localRemaining;
    }
    if (!mounted) return;
    _verificationCooldownTimer?.cancel();
    setState(() => _verificationCooldownRemaining = remaining);
    if (remaining <= Duration.zero) return;
    _verificationCooldownTimer = Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = _verificationCooldownRemaining - const Duration(seconds: 1);
      setState(
        () => _verificationCooldownRemaining = next > Duration.zero
            ? next
            : Duration.zero,
      );
      if (next <= Duration.zero) timer.cancel();
    });
  }

  String _verificationCooldownLabel() {
    final seconds = _verificationCooldownRemaining.inSeconds.clamp(0, 86400);
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return minutes > 0
        ? '${minutes}m ${remainder.toString().padLeft(2, '0')}s'
        : '${remainder}s';
  }

  Future<void> _resendVerificationEmail({bool automatic = false}) async {
    if (_sendingVerification ||
        _verificationCooldownRemaining > Duration.zero) {
      if (!automatic &&
          mounted &&
          _verificationCooldownRemaining > Duration.zero) {
        AppToast.info(
          context,
          'A link was just sent. You can request another in ${_verificationCooldownLabel()}.',
        );
      }
      return;
    }
    final last = _lastVerificationSentAt;
    if (last != null &&
        DateTime.now().difference(last) < _verificationResendWait) {
      if (!automatic && mounted) {
        final wait =
            _verificationResendWait.inSeconds -
            DateTime.now().difference(last).inSeconds;
        AppToast.info(
          context,
          'A link was just sent. Check your inbox and Spam folder, or wait '
          '$wait seconds to send another.',
        );
      }
      return;
    }
    setState(() => _sendingVerification = true);
    try {
      await AuthService.sendEmailVerification();
      _lastVerificationSentAt = DateTime.now();
      if (mounted) {
        setState(() {
          _verificationEmailSent = true;
          _verificationEmailError = null;
        });
        AppToast.success(
          context,
          'Verification email sent to $_verificationEmail. Check your inbox '
          'and Spam folder.',
        );
      }
    } catch (error) {
      debugPrint('[AUTH] Verification email failed: $error');
      if (mounted) {
        final problem = AuthService.verificationErrorMessage(error);
        setState(() {
          _verificationEmailSent = false;
          _verificationEmailError = problem;
        });
        AppToast.error(
          context,
          'Could not send the verification email. $problem',
        );
      }
    } finally {
      if (mounted) setState(() => _sendingVerification = false);
      await _refreshVerificationCooldown();
    }
  }

  Future<void> _checkEmailVerification() async {
    await _verifyAndContinue(showNotVerifiedMessage: true);
  }

  Future<void> _checkEmailVerificationAutomatically() async {
    await _verifyAndContinue(showNotVerifiedMessage: false);
  }

  Future<void> _verifyAndContinue({
    required bool showNotVerifiedMessage,
  }) async {
    if (!mounted ||
        _verificationBusy ||
        _currentView != AuthView.emailVerification) {
      return;
    }
    setState(() => _verificationBusy = true);
    try {
      final isVerified = await AuthService.reloadCurrentUserVerification();
      if (!mounted) return;
      if (!isVerified) {
        if (showNotVerifiedMessage) {
          AppToast.warning(
            context,
            'Your email is not verified yet. Open the link in your inbox, then check again.',
          );
        }
        return;
      }

      _verificationCooldownTimer?.cancel();
      if (_verificationCooldownRemaining > Duration.zero) {
        setState(() => _verificationCooldownRemaining = Duration.zero);
      }

      if (_verificationForRegistration &&
          _verificationRequest?.isExistingAccount != true) {
        // Verification is complete. Collect the municipality-specific address
        // before making profile, consent, or residency API calls.
        _stopVerificationMonitoring();
        setState(() {
          _verificationError = null;
          _currentView = AuthView.residency;
        });
      } else {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) throw StateError('No signed-in account was found.');
        await AuthService.ensureUserProfile(
          user,
          firstName: _registrationIdentity['firstName'],
          lastName: _registrationIdentity['lastName'],
          phoneNumber: _registrationIdentity['phone'],
        );
        await _openVerifiedUserArea();
        _stopVerificationMonitoring();
      }
    } catch (error) {
      if (mounted) {
        debugPrint('[AUTH] Email verification refresh failed: $error');
        final message = error is StateError
            ? error.message.toString()
            : error is FirebaseAuthException &&
                  error.code == 'network-request-failed'
            ? 'A network issue prevented PESO from refreshing your email status. Check your connection and try again.'
            : 'PESO could not refresh your email verification status. Check your connection and try again.';
        setState(() => _verificationError = message);
        if (showNotVerifiedMessage) AppToast.error(context, message);
      }
    } finally {
      if (mounted) setState(() => _verificationBusy = false);
    }
  }

  Future<void> _saveResidencyAndContinue() async {
    final request = _verificationRequest;
    final barangay = _residencyBarangay?.trim() ?? '';
    final address = _residencyAddressController.text.trim();
    if (request == null) {
      setState(() {
        _residencyError =
            'Your registration details expired. Please sign in and try again.';
      });
      return;
    }
    if (!pesoRegistrationBarangays.contains(barangay)) {
      setState(() => _residencyError = 'Choose your barangay in Montalban.');
      return;
    }
    if (address.length < 5) {
      setState(
        () => _residencyError =
            'Enter your house number, street, subdivision or sitio.',
      );
      return;
    }

    setState(() {
      _savingResidency = true;
      _residencyError = null;
    });
    try {
      final verified = await AuthService.reloadCurrentUserVerification();
      if (!verified) {
        if (!mounted) return;
        setState(() {
          _verificationError =
              'Please verify your email again before saving your address.';
          _currentView = AuthView.emailVerification;
        });
        _startVerificationMonitoring();
        return;
      }
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('No signed-in account was found.');

      await AuthService.ensureUserProfile(
        user,
        firstName: request.identity['firstName'],
        lastName: request.identity['lastName'],
        phoneNumber: request.identity['phone'],
        municipality: 'Montalban',
        barangay: barangay,
        address: address,
        rethrowOnProfileError: true,
      );

      final acceptedAt = request.termsAcceptedAt;
      final personalDataConsentAt = request.personalDataConsentAt;
      if (acceptedAt == null ||
          acceptedAt.isEmpty ||
          personalDataConsentAt == null ||
          personalDataConsentAt.isEmpty) {
        throw StateError(
          'Please accept the Terms and Conditions, Privacy Notice and data-processing consent before continuing.',
        );
      }
      await PesoApiClient.savePrivacyConsent(
        termsAcceptedAt: acceptedAt,
        personalDataConsentAt: personalDataConsentAt,
        policyVersion: pesoPrivacyNoticeVersion,
      );
      await PesoApiClient.updateAccountResidency(
        barangay: barangay,
        address: address,
      );
      await _saveRegistrationAvatar(request);
      await ApplicantDraftService.clear(
        registrationDraftScope(),
        'registration',
      );
      if (!mounted) return;
      setState(() {
        _registrationIdentity = <String, String>{
          ...request.identity,
          'municipality': 'Montalban',
          'barangay': barangay,
          'address': address,
        };
        _verificationRequest = null;
        _verificationForRegistration = false;
        _currentView = AuthView.onboarding;
      });
    } catch (error) {
      debugPrint('[AUTH] Verified account setup failed: $error');
      if (mounted) {
        final details = error is PesoApiException
            ? error.message
            : error is StateError
            ? error.message.toString()
            : 'Please check your connection and try again.';
        setState(() {
          _residencyError =
              'Your email is verified, but account setup could not finish. '
              'Your address is still here; please try again. $details';
        });
      }
    } finally {
      if (mounted) setState(() => _savingResidency = false);
    }
  }

  Future<void> _saveRegistrationAvatar(
    RegistrationVerificationRequest? request,
  ) async {
    if (request == null ||
        (request.photoBytes == null && request.avatarStyle == 'person')) {
      return;
    }
    try {
      if (request.photoBytes != null) {
        final uploaded = await PesoApiClient.uploadArtifact(
          fileName: request.photoName ?? 'profile.jpg',
          category: 'profile_photo',
          mimeType: (request.photoName ?? '').toLowerCase().endsWith('.png')
              ? 'image/png'
              : 'image/jpeg',
          bytes: request.photoBytes!,
        );
        if ((uploaded['id']?.toString().trim() ?? '').isEmpty) {
          throw StateError('The profile-photo upload returned no artifact ID.');
        }
      } else {
        await PesoApiClient.updateProfile({'avatarStyle': request.avatarStyle});
      }
    } catch (error) {
      if (mounted) {
        AppToast.warning(
          context,
          'Your account is verified, but the profile image could not be saved: $error',
        );
      }
    }
  }

  Future<void> _openVerifiedUserArea() async {
    final role = await AuthService.getCurrentUserRole();
    if (!mounted) return;
    var openAdmin = false;
    if (shouldOpenAdminArea(role)) {
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Admin debug'),
          content: const Text(
            'Choose your PESO workspace. Admin features still require server authorization.',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, 'user'),
              child: const Text('Login as User'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'admin'),
              child: const Text('Login as Admin'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      openAdmin = choice == 'admin';
    }
    final navigator = Navigator.of(context);
    if (openAdmin) {
      replaceWithAdminWorkspace(navigator);
    } else {
      replaceWithUserWorkspace(navigator);
    }
  }

  /// Registration data inherited by the resume builder, ChatGPT resume reader, and
  /// the NSRP form. Values captured by the register form are preferred; when
  /// they are missing (for example after a Google sign-up), they are resolved
  /// from the authenticated PESO profile and the Firebase account.
  Future<Map<String, String>> _resolveRegistrationIdentity() async {
    final captured = _registrationIdentity;
    if ((captured['firstName'] ?? '').trim().isNotEmpty ||
        (captured['lastName'] ?? '').trim().isNotEmpty ||
        (captured['email'] ?? '').trim().isNotEmpty) {
      return captured;
    }

    var firstName = '';
    var lastName = '';
    var email = '';
    var phone = '';

    try {
      final profile = await AuthService.getCurrentUserProfile();
      firstName = (profile['firstName'] as String? ?? '').trim();
      lastName = (profile['lastName'] as String? ?? '').trim();
      email = (profile['email'] as String? ?? '').trim();
      phone = (profile['phoneNumber'] as String? ?? '').trim();
    } catch (error) {
      debugPrint('[ONBOARDING] PESO profile lookup unavailable ($error).');
    }

    try {
      if (Firebase.apps.isNotEmpty) {
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          if (email.isEmpty) email = (user.email ?? '').trim();
          if (phone.isEmpty) phone = (user.phoneNumber ?? '').trim();
          if (firstName.isEmpty && lastName.isEmpty) {
            final parts = (user.displayName ?? '')
                .trim()
                .split(RegExp(r'\s+'))
                .where((part) => part.isNotEmpty)
                .toList();
            if (parts.isNotEmpty) {
              firstName = parts.first;
              lastName = parts.length > 1 ? parts.sublist(1).join(' ') : '';
            }
          }
        }
      }
    } catch (error) {
      debugPrint(
        '[ONBOARDING] Firebase identity fallback unavailable ($error).',
      );
    }

    final resolved = <String, String>{
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'phone': phone,
    };
    _registrationIdentity = resolved;
    return resolved;
  }

  @override
  Widget build(BuildContext context) {
    // Rendered inside a modal popup on the public site: show just the form.
    if (widget.embedded) return _buildEmbeddedAuth();
    // The site navigation and footer keep the fixed brand green they use on
    // every public page; the auth content itself follows light/dark theme.
    // The installed app has its own sign-in screen with no website pages
    // (no site navigation or footer).
    if (AppInstallMode.isInstalledApp) return _buildAppAuth();
    const Color brandGreen = PesoTokens.brandGreen;
    final showAuthVideo =
        _currentView == AuthView.login || _currentView == AuthView.register;
    final videoOverlay = context.isPesoDark
        ? const Color(0x99071810)
        : const Color(0x8CFFFFFF);

    return Scaffold(
      backgroundColor: context.pesoPageSurface,
      body: Stack(
        children: [
          if (showAuthVideo) ...[
            const Positioned.fill(
              child: _AuthVideoBackground(
                key: ValueKey<String>('auth-video-background'),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: videoOverlay),
                ),
              ),
            ),
          ],
          SingleChildScrollView(
            controller: _scrollController,
            child: Column(
              children: [
                const SizedBox(height: 90),
                _buildAuthLayout(),
                GlobalFooter(
                  pesoGreen: brandGreen,
                  onTabSelected: (index) => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const LandingPage()),
                  ),
                ),
              ],
            ),
          ),
          _buildStickyHeader(brandGreen),
        ],
      ),
    );
  }

  /// Compact card used when the sign-in/registration flow is opened as a
  /// popup over the landing page. Uses the same state machine, so email
  /// verification and onboarding continue normally after the popup closes.
  Widget _buildEmbeddedAuth() {
    final close = widget.onClose ?? () => Navigator.maybePop(context);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
              child: Container(
                key: const ValueKey<String>('auth-form-card'),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: context.pesoSurface,
                  borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
                  border: Border.all(color: context.pesoBorder),
                  boxShadow: context.isPesoDark ? null : PesoTokens.shadowMD,
                ),
                child: _authFormSwitcher(),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              key: const Key('auth-popup-close'),
              tooltip: 'Close',
              onPressed: close,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }

  /// The app's sign-in and registration screen: a brand-green header with
  /// the seal, and the form on a sheet that rises over it.
  Widget _buildAppAuth() {
    final media = MediaQuery.of(context);
    final heroHeight = (media.size.height * 0.32).clamp(250.0, 320.0);
    final reduceMotion = media.disableAnimations;
    // The form below has its own title, so the header carries the brand
    // line and a short note about the current step.
    const greeting = 'Trabaho sa PESO,\nBayan ng Montalban.';
    final detail = switch (_currentView) {
      AuthView.login => 'Find work and follow your applications.',
      AuthView.register => 'One account for the JobKonek app and website.',
      AuthView.emailVerification => 'Verify your email to continue.',
      AuthView.residency => 'Add your Montalban address to continue.',
      AuthView.onboarding => 'Set up your resume and NSRP Form 1.',
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        key: const ValueKey<String>('app-auth'),
        backgroundColor: context.pesoSurface,
        body: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: heroHeight + 40,
              child: _AppAuthHero(
                greeting: greeting,
                detail: detail,
                bottomInset: 40,
              ),
            ),
            SingleChildScrollView(
              controller: _scrollController,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: media.size.height),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: heroHeight),
                    // The sheet rises into place the first time.
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutQuart,
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, 48 * (1 - t)),
                          child: child,
                        ),
                      ),
                      child: Container(
                        key: const ValueKey<String>('auth-form-card'),
                        constraints: BoxConstraints(
                          minHeight: media.size.height - heroHeight,
                        ),
                        decoration: BoxDecoration(
                          color: context.pesoSurface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x1A00321A),
                              blurRadius: 24,
                              offset: Offset(0, -6),
                            ),
                          ],
                        ),
                        padding: EdgeInsets.fromLTRB(
                          20,
                          12,
                          20,
                          24 + media.padding.bottom,
                        ),
                        child: Column(
                          children: [
                            // Sheet grabber, a quiet native cue.
                            Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: context.pesoBorder,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 520,
                                ),
                                child: _authFormSwitcher(),
                              ),
                            ),
                          ],
                        ),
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

  /// The current form, cross-fading when the view changes.
  Widget _authFormSwitcher() {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey<AuthView>(_currentView),
        child: _buildCurrentAuthView(context.pesoAccent, !context.isPesoDark),
      ),
    );
  }

  Widget _buildStickyHeader(Color pesoGreen) {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      top: 0,
      left: 0,
      right: 0,
      child: GlobalNavBar(
        pesoGreen: pesoGreen,
        activePageIndex: -1,
        onRegisterTap: () => setState(() => _currentView = AuthView.register),
        onLoginTap: () => setState(() => _currentView = AuthView.login),
        onTabSelected: (index) => Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const LandingPage()),
        ),
      ),
    );
  }

  /// Leaves the website sign-in/registration page and returns to the public
  /// home. When the page was opened from the landing page, this pops back to
  /// the exact home state; when it is the root screen, it replaces itself
  /// with the landing page instead of leaving a dead end.
  void _closeToHome() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    navigator.pushReplacement(
      MaterialPageRoute(builder: (_) => const LandingPage()),
    );
  }

  /// Desktop (>= 900px): one card split into a photo brand panel and the
  /// form. Phones and tablets: a small brand header above a single form card.
  Widget _buildAuthLayout() {
    final width = MediaQuery.sizeOf(context).width;
    final split = width >= 900;
    final compact = width < 600;
    final isLogin = _currentView == AuthView.login;
    final showVideoBackground = isLogin || _currentView == AuthView.register;
    final dark = context.isPesoDark;
    final formMaxWidth = isLogin ? 420.0 : 520.0;
    final form = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.015),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey<AuthView>(_currentView),
        child: _buildCurrentAuthView(context.pesoAccent, !dark),
      ),
    );
    // A visible close control on the website Login/Register page returns to
    // the public home. The modal popup variant has its own close button and
    // the installed app has no public home, so this only renders here.
    final formWithClose = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            key: const Key('auth-page-close'),
            tooltip: 'Close',
            onPressed: _closeToHome,
            icon: const Icon(Icons.close_rounded, size: 22),
            visualDensity: VisualDensity.compact,
          ),
        ),
        const SizedBox(height: 4),
        form,
      ],
    );
    final cardDecoration = BoxDecoration(
      color: context.pesoSurface.withValues(
        alpha: showVideoBackground ? 0.68 : 1,
      ),
      borderRadius: BorderRadius.circular(
        split ? PesoTokens.radiusXL : PesoTokens.radiusLG,
      ),
      border: Border.all(color: context.pesoBorder),
      boxShadow: dark ? null : PesoTokens.shadowMD,
    );

    if (!split) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 32,
          compact ? 24 : 40,
          compact ? 16 : 32,
          compact ? 40 : 64,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: formMaxWidth + 80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _AuthCompactBrandHeader(),
                const SizedBox(height: 20),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: Container(
                    key: const ValueKey<String>('auth-form-card'),
                    padding: EdgeInsets.all(compact ? 20 : 32),
                    decoration: cardDecoration,
                    child: formWithClose,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Container(
            key: const ValueKey<String>('auth-form-card'),
            clipBehavior: Clip.antiAlias,
            decoration: cardDecoration,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final panelWidth = (constraints.maxWidth * 0.44)
                    .clamp(380.0, 520.0)
                    .toDouble();
                // The panel is positioned so it always matches the form's
                // height (login is short, registration is long).
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: panelWidth,
                      child: _AuthBrandPanel(
                        isLogin: isLogin,
                        showVideoBackground: showVideoBackground,
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: panelWidth),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 680),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 56,
                              vertical: 48,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: formMaxWidth,
                              ),
                              child: formWithClose,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentAuthView(Color pesoGreen, bool isLight) {
    switch (_currentView) {
      case AuthView.login:
        return LoginForm(
          pesoGreen: pesoGreen,
          isLight: isLight,
          onSwitchToRegister: () =>
              setState(() => _currentView = AuthView.register),
          onEmailVerificationRequired: _requireLoginVerification,
        );
      case AuthView.register:
        return RegisterForm(
          pesoGreen: pesoGreen,
          isLight: isLight,
          onSwitchToLogin: () => setState(() => _currentView = AuthView.login),
          onEmailVerificationRequired: _requireRegistrationVerification,
          onProceedToResidency: _requireRegistrationResidency,
          onGoogleExistingAccount: () => unawaited(_openVerifiedUserArea()),
          onProceedToOnboarding: (identity) => setState(() {
            _registrationIdentity = identity;
            _currentView = AuthView.onboarding;
          }),
        );
      case AuthView.emailVerification:
        return _buildEmailVerificationView(pesoGreen, isLight);
      case AuthView.residency:
        return _buildResidencyView(pesoGreen, isLight);
      case AuthView.onboarding:
        return _buildOnboardingView(pesoGreen, isLight);
    }
  }

  Widget _buildEmailVerificationView(Color pesoGreen, bool isLight) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: PesoIconBadge(icon: Icons.mark_email_read_outlined, size: 56),
        ),
        const SizedBox(height: 20),
        Text('Verify your email first', style: PesoType.pageTitle(context)),
        const SizedBox(height: 8),
        Text(
          _verificationEmailSent
              ? 'We sent a verification link to'
              : 'Email verification is required for',
          style: PesoType.body(context),
        ),
        const SizedBox(height: 2),
        Text(
          _verificationEmail,
          style: PesoType.label(context).copyWith(fontSize: 16),
        ),
        const SizedBox(height: 16),
        if (_verificationEmailError != null) ...[
          PesoNotice(
            tone: PesoTone.danger,
            message:
                'We could not send the verification email. $_verificationEmailError',
          ),
          const SizedBox(height: 16),
        ],
        if (_verificationError != null) ...[
          PesoNotice(tone: PesoTone.danger, message: _verificationError!),
          const SizedBox(height: 16),
        ],
        if (_verificationCooldownRemaining > Duration.zero) ...[
          PesoNotice(
            tone: PesoTone.info,
            message:
                'You can request another verification email in ${_verificationCooldownLabel()}.',
          ),
          const SizedBox(height: 12),
        ],
        Text(
          _verificationEmailSent
              ? 'Open the link in your inbox, then come back here. You can continue only after the address is verified.'
              : 'Open the verification link in your inbox, then come back here. If you need a new link, use the resend button below.',
          style: PesoType.body(context),
        ),
        const SizedBox(height: 12),
        const PesoNotice(
          tone: PesoTone.info,
          message:
              'Not in your inbox? Check Spam, Junk, Promotions or Updates. '
              'The email comes from noreply@capstone-4th-year-peso-ai.firebaseapp.com '
              'and can take a few minutes.',
        ),
        const SizedBox(height: 24),
        PesoButton(
          label: 'I verified my email',
          icon: Icons.verified_user_outlined,
          loading: _verificationBusy,
          onPressed: _checkEmailVerification,
          expand: true,
          large: true,
        ),
        const SizedBox(height: 8),
        PesoButton(
          key: const Key('resend-verification-email'),
          label: _sendingVerification
              ? 'Sending…'
              : _verificationCooldownRemaining > Duration.zero
              ? 'Resend available in ${_verificationCooldownLabel()}'
              : 'Resend verification email',
          variant: PesoButtonVariant.secondary,
          loading: _sendingVerification,
          onPressed:
              _verificationBusy ||
                  _sendingVerification ||
                  _verificationCooldownRemaining > Duration.zero
              ? null
              : () => _resendVerificationEmail(),
          expand: true,
        ),
        const SizedBox(height: 4),
        PesoButton(
          label: 'Use a different account',
          variant: PesoButtonVariant.text,
          expand: true,
          onPressed: _verificationBusy
              ? null
              : () async {
                  _stopVerificationMonitoring();
                  await AuthService.signOut();
                  if (!mounted) return;
                  setState(() {
                    _verificationRequest = null;
                    _registrationIdentity = const <String, String>{};
                    _currentView = _verificationForRegistration
                        ? AuthView.register
                        : AuthView.login;
                  });
                },
        ),
      ],
    );
  }

  Widget _buildResidencyView(Color pesoGreen, bool isLight) {
    final request = _verificationRequest;
    final identity = request?.identity ?? const <String, String>{};
    final photoUrl = request?.profilePhotoUrl ?? '';
    return Column(
      key: const ValueKey<String>('registration-residency-step'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Step 1 of 2', style: PesoType.caption(context)),
        const SizedBox(height: 8),
        Text('Your Montalban address', style: PesoType.pageTitle(context)),
        const SizedBox(height: 8),
        Text(
          'Your email is verified. Add your barangay and full address to finish setting up your PESO account.',
          style: PesoType.body(context),
        ),
        const SizedBox(height: 20),
        if (photoUrl.isNotEmpty || identity['firstName']?.isNotEmpty == true)
          Row(
            children: [
              PesoProfileAvatar(
                radius: 24,
                style: request?.avatarStyle ?? 'person',
                photoBytes: request?.photoBytes,
                photoUrl: photoUrl,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  [
                    identity['firstName'] ?? '',
                    identity['lastName'] ?? '',
                  ].where((part) => part.isNotEmpty).join(' '),
                  style: PesoType.label(context),
                ),
              ),
            ],
          ),
        if (photoUrl.isNotEmpty || identity['firstName']?.isNotEmpty == true)
          const SizedBox(height: 20),
        RegistrationResidencyFields(
          barangay: _residencyBarangay,
          addressController: _residencyAddressController,
          enabled: !_savingResidency,
          onBarangayChanged: (value) =>
              setState(() => _residencyBarangay = value),
        ),
        if (_residencyError != null) ...[
          const SizedBox(height: 16),
          PesoNotice(tone: PesoTone.danger, message: _residencyError!),
        ],
        const SizedBox(height: 20),
        PesoButton(
          key: const Key('registration-residency-continue'),
          label: 'Save address and continue',
          icon: Icons.arrow_forward_rounded,
          loading: _savingResidency,
          onPressed: _savingResidency ? null : _saveResidencyAndContinue,
          expand: true,
          large: true,
        ),
      ],
    );
  }

  Widget _buildOnboardingView(Color pesoGreen, bool isLight) {
    final upload = _buildResumeChoiceCard(
      'upload',
      Icons.upload_file_rounded,
      'Upload my resume',
      'We read the PDF or photo you already have.',
      pesoGreen,
      isLight,
    );
    final build = _buildResumeChoiceCard(
      'build',
      Icons.edit_note_rounded,
      'Build a resume here',
      'Fill in a simple form, step by step.',
      pesoGreen,
      isLight,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Step 2 of 2', style: PesoType.caption(context)),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < 2; i++) ...[
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: pesoGreen,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              if (i == 0) const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'How would you like to add your resume?',
          style: PesoType.pageTitle(context),
        ),
        const SizedBox(height: 8),
        Text(
          'Your resume fills in your NSRP form and helps match you with local jobs.',
          style: PesoType.body(context),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [upload, const SizedBox(height: 12), build],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: upload),
                  const SizedBox(width: 12),
                  Expanded(child: build),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 28),
        PesoButton(
          label: _onboardingBusy
              ? 'Please wait…'
              : (_selectedResumeType == 'upload'
                    ? 'Choose my resume file'
                    : 'Open the resume builder'),
          icon: _selectedResumeType == 'upload'
              ? Icons.upload_file_rounded
              : Icons.arrow_forward_rounded,
          loading: _onboardingBusy,
          onPressed: _onboardingBusy ? null : _completeOnboarding,
          expand: true,
          large: true,
        ),
        if (_supportsResumeCamera) ...[
          const SizedBox(height: 10),
          PesoButton(
            key: const Key('resume-camera-capture'),
            label: _isCapturingResume
                ? 'Opening camera…'
                : 'Photograph my resume',
            icon: Icons.camera_alt_outlined,
            variant: PesoButtonVariant.secondary,
            loading: _isCapturingResume,
            onPressed: _onboardingBusy || _isCapturingResume
                ? null
                : _captureResumeAndContinue,
            expand: true,
          ),
          const SizedBox(height: 8),
          Text(
            'Allow camera access to capture one page. For multiple pages, choose a PDF or upload a file instead.',
            textAlign: TextAlign.center,
            style: PesoType.caption(context),
          ),
        ],
      ],
    );
  }

  Widget _buildResumeChoiceCard(
    String type,
    IconData icon,
    String title,
    String subtitle,
    Color pesoGreen,
    bool isLight,
  ) {
    final isSelected = _selectedResumeType == type;
    final radius = BorderRadius.circular(PesoTokens.radiusLG);
    return Semantics(
      button: true,
      selected: isSelected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: isSelected ? context.pesoSoftGreen : context.pesoSurface,
          borderRadius: radius,
          border: Border.all(
            color: isSelected ? pesoGreen : context.pesoBorder,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: _onboardingBusy
                ? null
                : () => setState(() => _selectedResumeType = type),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PesoIconBadge(icon: icon, size: 40),
                      const Spacer(),
                      Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: isSelected ? pesoGreen : context.pesoTextMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    style: PesoType.label(context).copyWith(fontSize: 15.5),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: PesoType.caption(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Photo panel on the left of the desktop sign-in card. A real PESO
/// Montalban job fair photo under a deep green duotone, the PESO seal, and
/// plain statements of what the account is for.
class _AuthBrandPanel extends StatelessWidget {
  const _AuthBrandPanel({
    required this.isLogin,
    required this.showVideoBackground,
  });

  final bool isLogin;
  final bool showVideoBackground;

  static const List<double> _greyscale = <double>[
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];

  @override
  Widget build(BuildContext context) {
    const onPhoto = PesoTokens.textOnGreen;
    final facts = <(IconData, String)>[
      (Icons.work_outline_rounded, 'See current PESO Montalban job openings'),
      (Icons.description_outlined, 'Match jobs to your resume and NSRP form'),
      (Icons.timeline_rounded, 'Follow each application you save'),
    ];
    return ClipRect(
      key: const ValueKey<String>('auth-brand-panel'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Slight zoom crops the printed event banners at the photo edges.
          ExcludeSemantics(
            child: Opacity(
              opacity: showVideoBackground ? 0.18 : 1,
              child: Transform.scale(
                scale: 1.22,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix(_greyscale),
                  child: Image.asset(
                    'lib/assets/peso_gallery/peso_mega_jobfair_m8.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  PesoTokens.brandGreenDeep.withValues(
                    alpha: showVideoBackground ? 0.48 : 0.80,
                  ),
                  PesoTokens.brandGreenDark.withValues(
                    alpha: showVideoBackground ? 0.38 : 0.72,
                  ),
                  PesoTokens.brandGreenDeep.withValues(
                    alpha: showVideoBackground ? 0.68 : 0.97,
                  ),
                ],
                stops: const [0, 0.45, 1],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _PesoSealTitle(onPhoto: true),
                const Spacer(),
                Text(
                  'Trabaho sa PESO,\nBayan ng Montalban.',
                  style: TextStyle(
                    color: onPhoto,
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    height: 1.12,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isLogin
                      ? 'Sign in to see jobs that fit your resume and check on the applications you saved.'
                      : 'Create an account to fill in your NSRP form once and get matched with local openings.',
                  style: TextStyle(
                    color: onPhoto.withValues(alpha: 0.86),
                    fontSize: 15.5,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: 28),
                for (final (icon, text) in facts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: onPhoto.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(
                              PesoTokens.radiusMD,
                            ),
                          ),
                          child: Icon(icon, size: 19, color: onPhoto),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            text,
                            style: TextStyle(
                              color: onPhoto.withValues(alpha: 0.94),
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  'Photo: PESO Montalban Mega Job Fair',
                  style: TextStyle(
                    color: onPhoto.withValues(alpha: 0.6),
                    fontSize: 12.5,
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

/// Brand header shown above the form card on phones and tablets.
/// Brand header of the app's sign-in screen: the seal and name on brand
/// green, with a greeting that changes with the form below it.
class _AppAuthHero extends StatelessWidget {
  const _AppAuthHero({
    required this.greeting,
    required this.detail,
    required this.bottomInset,
  });

  final String greeting;
  final String detail;

  /// Height hidden under the rising sheet.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final dark = context.isPesoDark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF0B2C1B), Color(0xFF04140B)]
              : const [PesoTokens.brandGreen, PesoTokens.brandGreenDeep],
        ),
      ),
      child: Stack(
        children: [
          // Two soft rings for depth, echoing the splash.
          Positioned(
            right: -60,
            top: -40,
            child: _HeroRing(size: 220, opacity: 0.10),
          ),
          Positioned(
            right: 30,
            top: 60,
            child: _HeroRing(size: 120, opacity: 0.07),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 24, bottomInset + 28),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
                duration: const Duration(milliseconds: 550),
                curve: Curves.easeOutQuart,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 12 * (1 - t)),
                    child: child,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 12,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: Image.asset(
                              'lib/assets/peso_app_icon.png',
                              fit: BoxFit.contain,
                              semanticLabel: 'PESO Montalban seal',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'JobKonek',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -0.2,
                              ),
                            ),
                            Text(
                              'PESO Montalban',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Color(0xBFFFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    // Shrinks to fit on short screens instead of overflowing.
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: Alignment.bottomLeft,
                              children: [...previous, ?current],
                            ),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.15),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: Column(
                              key: ValueKey<String>(detail),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  greeting,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 28,
                                    height: 1.15,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  detail,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14.5,
                                    height: 1.4,
                                    color: Color(0xD9FFFFFF),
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
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroRing extends StatelessWidget {
  const _HeroRing({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: opacity),
            width: 18,
          ),
        ),
      ),
    );
  }
}

class _AuthCompactBrandHeader extends StatelessWidget {
  const _AuthCompactBrandHeader();

  @override
  Widget build(BuildContext context) {
    // The top bar already shows the seal and name, so phones get the brand
    // line instead of repeating the logo.
    return Column(
      key: const ValueKey<String>('auth-compact-brand-header'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Trabaho sa PESO, Bayan ng Montalban.',
          style: PesoType.sectionTitle(context).copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Public Employment Service Office, Montalban, Rizal',
          style: PesoType.caption(context).copyWith(fontSize: 13.5),
        ),
      ],
    );
  }
}

/// PESO seal with the product name and its home office.
class _PesoSealTitle extends StatelessWidget {
  const _PesoSealTitle({required this.onPhoto});

  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final titleColor = onPhoto
        ? PesoTokens.textOnGreen
        : context.pesoTextPrimary;
    final subtitleColor = onPhoto
        ? PesoTokens.textOnGreen.withValues(alpha: 0.78)
        : context.pesoTextSecondary;
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: PesoTokens.surfaceWhite,
            shape: BoxShape.circle,
            border: onPhoto ? null : Border.all(color: context.pesoBorder),
          ),
          child: ClipOval(
            child: Image.asset(
              'lib/assets/peso_app_icon.png',
              fit: BoxFit.contain,
              semanticLabel: 'PESO Montalban seal',
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'PESO JobKonek',
                style: TextStyle(
                  color: titleColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Public Employment Service Office, Montalban, Rizal',
                style: TextStyle(color: subtitleColor, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthVideoBackground extends StatefulWidget {
  const _AuthVideoBackground({super.key});

  @override
  State<_AuthVideoBackground> createState() => _AuthVideoBackgroundState();
}

class _AuthVideoBackgroundState extends State<_AuthVideoBackground>
    with WidgetsBindingObserver {
  late final VideoPlayerController _controller;
  bool _videoReady = false;
  bool _reducedMotion = false;
  bool _videoErrorReported = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = VideoPlayerController.asset('lib/assets/wawa_video.mp4');
    _controller.addListener(_handleVideoValue);
    unawaited(_initializeVideo());
  }

  Future<void> _initializeVideo() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(true);
      await _controller.setVolume(0);
      if (!mounted) return;
      setState(() => _videoReady = true);
      if (!_reducedMotion) await _setVideoPlayback(true);
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('initialize', error, stackTrace);
    }
  }

  void _reportVideoError(String action, Object error, StackTrace stackTrace) {
    debugPrint('[AUTH_BACKGROUND_VIDEO] Could not $action video: $error');
    if (error is! UnimplementedError) debugPrintStack(stackTrace: stackTrace);
  }

  void _handleVideoValue() {
    final error = _controller.value.errorDescription;
    if (error == null || _videoErrorReported) return;
    _videoErrorReported = true;
    debugPrint('[AUTH_BACKGROUND_VIDEO] Playback failed: $error');
    if (mounted && _videoReady) setState(() => _videoReady = false);
  }

  Future<void> _setVideoPlayback(bool play) async {
    try {
      if (play) {
        await _controller.play();
      } else {
        await _controller.pause();
      }
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('update playback for', error, stackTrace);
    }
  }

  Future<void> _disposeVideoController() async {
    try {
      await _controller.dispose();
    } on PlatformException catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    } on UnimplementedError catch (error, stackTrace) {
      _reportVideoError('dispose', error, stackTrace);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion == reducedMotion) return;
    _reducedMotion = reducedMotion;
    if (_videoReady) unawaited(_setVideoPlayback(!reducedMotion));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_videoReady) return;
    unawaited(
      _setVideoPlayback(state == AppLifecycleState.resumed && !_reducedMotion),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_handleVideoValue);
    unawaited(_disposeVideoController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_videoReady) return const SizedBox.expand();
    final size = _controller.value.size;
    if (size.width <= 0 || size.height <= 0) return const SizedBox.expand();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: VideoPlayer(_controller),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResumeCameraCaptureDialog extends StatefulWidget {
  const _ResumeCameraCaptureDialog();

  @override
  State<_ResumeCameraCaptureDialog> createState() =>
      _ResumeCameraCaptureDialogState();
}

class _ResumeCameraCaptureDialogState extends State<_ResumeCameraCaptureDialog>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    if (_initializing && _controller != null) return;
    if (mounted) setState(() => _initializing = true);
    CameraController? nextController;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera device was found.');
      var selectedCamera = cameras.first;
      for (final camera in cameras) {
        if (camera.lensDirection == CameraLensDirection.back) {
          selectedCamera = camera;
          break;
        }
      }
      nextController = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await nextController.initialize();
      if (!mounted) {
        await nextController.dispose();
        return;
      }
      final previous = _controller;
      setState(() {
        _controller = nextController;
        _errorMessage = null;
      });
      await previous?.dispose();
    } catch (error) {
      await nextController?.dispose();
      if (mounted) setState(() => _errorMessage = _friendlyCameraError(error));
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  String _friendlyCameraError(Object error) {
    if (error is CameraException) {
      switch (error.code) {
        case 'CameraAccessDenied':
        case 'cameraPermission':
          return 'Camera permission was denied. Allow camera access in your browser or device settings, then try again.';
        case 'CameraAccessDeniedWithoutPrompt':
          return 'Camera access is blocked. Enable camera permission for this site in your browser settings.';
        case 'CameraAccessRestricted':
          return 'Camera access is restricted on this device.';
        default:
          return 'The camera could not start (${error.code}). Check that another app is not using it.';
      }
    }
    return 'No camera could be opened. Allow camera access or choose a JPG/PNG/PDF from your device.';
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('The camera returned an empty image.');
      }
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (error) {
      if (mounted) setState(() => _errorMessage = _friendlyCameraError(error));
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final current = _controller;
      _controller = null;
      if (current != null) {
        unawaited(current.dispose());
      }
    } else if (state == AppLifecycleState.resumed &&
        _controller == null &&
        !_initializing) {
      _initializeCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 720,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Photograph your resume',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close camera',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_initializing)
                const SizedBox(
                  height: 320,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_errorMessage != null || controller == null)
                SizedBox(
                  height: 260,
                  child: Center(
                    child: Text(
                      _errorMessage ?? 'Camera unavailable.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: controller.value.aspectRatio,
                    child: CameraPreview(controller),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Place the full page inside the frame. Use good lighting and keep the text in focus.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _capturing
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _initializing || _capturing || controller == null
                          ? (_errorMessage == null ? null : _initializeCamera)
                          : _capture,
                      icon: Icon(
                        _errorMessage == null
                            ? Icons.camera_alt
                            : Icons.refresh,
                      ),
                      label: Text(
                        _capturing
                            ? 'Capturing...'
                            : _errorMessage != null
                            ? 'Retry camera'
                            : 'Capture page',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
