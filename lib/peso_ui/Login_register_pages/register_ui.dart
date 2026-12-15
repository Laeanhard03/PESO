import 'dart:async';

import '../../peso_services/applicant_draft_service.dart';
import '../../peso_services/registration_draft_scope.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

import '../../peso_services/peso_api_client.dart';
import '../User/user_profile_avatar.dart';

import '../../peso_services/app_toast.dart';

import '../../peso_services/auth_service.dart';
import 'privacy_notice.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import '../Reusable_Designs/spotlight_tour.dart';

class RegisterForm extends StatefulWidget {
  final Color pesoGreen;
  final bool isLight;
  final VoidCallback onSwitchToLogin;

  /// Optional test seam for browser popup cancellation.
  final Future<void> Function()? googleSignIn;

  /// Registration values handed to the onboarding step so the resume builder,
  /// the AI extractor, and the NSRP form inherit the registered applicant's
  /// names (and contact values) instead of asking for them again.
  final ValueChanged<Map<String, String>> onProceedToOnboarding;
  final ValueChanged<RegistrationVerificationRequest>
  onEmailVerificationRequired;

  const RegisterForm({
    super.key,
    required this.pesoGreen,
    required this.isLight,
    required this.onSwitchToLogin,
    this.googleSignIn,
    required this.onProceedToOnboarding,
    required this.onEmailVerificationRequired,
  });

  @override
  State<RegisterForm> createState() => _RegisterFormState();
}

class RegistrationVerificationRequest {
  const RegistrationVerificationRequest({
    required this.identity,
    required this.avatarStyle,
    this.photoBytes,
    this.photoName,
    this.verificationEmailSent = false,
    this.verificationEmailError,
    this.termsAcceptedAt,
    this.personalDataConsentAt,
  });

  final Map<String, String> identity;
  final String avatarStyle;
  final Uint8List? photoBytes;
  final String? photoName;
  final bool verificationEmailSent;
  final String? verificationEmailError;
  final String? termsAcceptedAt;
  final String? personalDataConsentAt;
}

class _GoogleShimmer extends StatefulWidget {
  const _GoogleShimmer({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_GoogleShimmer> createState() => _GoogleShimmerState();
}

class _GoogleShimmerState extends State<_GoogleShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _timer;
  bool _animationsDisabled = false;
  bool _hasShimmered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _scheduleShimmer(first: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (_animationsDisabled == animationsDisabled) return;
    _animationsDisabled = animationsDisabled;
    _scheduleShimmer(first: !_hasShimmered);
  }

  @override
  void didUpdateWidget(covariant _GoogleShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _scheduleShimmer(first: !_hasShimmered);
    }
  }

  void _scheduleShimmer({bool first = false}) {
    _timer?.cancel();
    if (!widget.enabled || _animationsDisabled) {
      _controller.stop();
      return;
    }
    _timer = Timer(
      first ? const Duration(milliseconds: 350) : const Duration(seconds: 4),
      _startShimmer,
    );
  }

  void _startShimmer() {
    if (!mounted || !widget.enabled || _animationsDisabled) return;
    _controller.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      _hasShimmered = true;
      _scheduleShimmer();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || _animationsDisabled) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final start = -1.8 + _controller.value * 3.6;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(start, 0),
            end: Alignment(start + 0.65, 0),
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: 0.24),
              Colors.transparent,
            ],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

class _RegisterFormState extends State<RegisterForm> {
  final GlobalKey<SpotlightTourState> _tourKey =
      GlobalKey<SpotlightTourState>();
  final GlobalKey _nameTourKey = GlobalKey(debugLabel: 'register-first-name');
  final GlobalKey _emailTourKey = GlobalKey(debugLabel: 'register-email');
  final GlobalKey _barangayTourKey = GlobalKey(debugLabel: 'register-barangay');
  final GlobalKey _consentTourKey = GlobalKey(debugLabel: 'register-consent');
  final GlobalKey _actionTourKey = GlobalKey(
    debugLabel: 'register-next-button',
  );
  final GlobalKey _avatarTourKey = GlobalKey(
    debugLabel: 'register-avatar-options',
  );
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  Timer? _draftTimer;
  bool _restoring = false;
  String _lastRestoreEmail = '';
  String _draftStatus = 'Offline Draft';
  bool _termsAccepted = false;
  bool _personalDataConsent = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _emailController,
      _firstNameController,
      _lastNameController,
      _phoneController,
      _addressController,
    ]) {
      controller.addListener(_onRegistrationEdited);
    }
  }

  void _onRegistrationEdited() {
    if (_restoring) return;
    _draftTimer?.cancel();
    if (mounted) setState(() => _draftStatus = 'Saving');
    _draftTimer = Timer(const Duration(milliseconds: 750), () {
      unawaited(_persistRegistrationDraft());
    });
  }

  Future<void> _persistRegistrationDraft() async {
    final email = _emailController.text.trim().toLowerCase();
    if (!email.contains('@') || !email.contains('.')) return;
    if (_lastRestoreEmail != email) {
      _lastRestoreEmail = email;
      final stored = await ApplicantDraftService.read(
        registrationDraftScope(),
        'registration',
      );
      if (stored != null &&
          stored['email']?.toString().toLowerCase() != email) {
        // A different applicant used this tab; do not expose their fields.
        await ApplicantDraftService.clear(
          registrationDraftScope(),
          'registration',
        );
      }
      if (stored != null &&
          stored['email']?.toString().toLowerCase() == email &&
          mounted &&
          _emailController.text.trim().toLowerCase() == email) {
        _restoring = true;
        if (_firstNameController.text.isEmpty) {
          _firstNameController.text = stored['firstName']?.toString() ?? '';
        }
        if (_lastNameController.text.isEmpty) {
          _lastNameController.text = stored['lastName']?.toString() ?? '';
        }
        if (_phoneController.text.isEmpty) {
          _phoneController.text = stored['phone']?.toString() ?? '';
        }
        if (_addressController.text.isEmpty) {
          _addressController.text = stored['address']?.toString() ?? '';
        }
        final savedBarangay = stored['barangay']?.toString() ?? '';
        if (_barangay == null && barangays.contains(savedBarangay)) {
          _barangay = savedBarangay;
        }
        _restoring = false;
      }
    }
    try {
      await ApplicantDraftService.write(
        registrationDraftScope(),
        'registration',
        <String, dynamic>{
          'email': email,
          'firstName': _firstNameController.text.trim(),
          'lastName': _lastNameController.text.trim(),
          'phone': _phoneController.text.trim(),
          'barangay': _barangay ?? '',
          'address': _addressController.text.trim(),
          'draftUpdatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      );
      if (mounted) setState(() => _draftStatus = 'Offline Draft');
    } catch (_) {
      if (mounted) setState(() => _draftStatus = 'Sync Failed');
    }
  }

  static const barangays = <String>[
    'Balite',
    'Burgos',
    'Geronimo',
    'Macabud',
    'Manggahan',
    'Mascap',
    'Puray',
    'Rosario',
    'San Isidro',
    'San Jose',
    'San Rafael',
  ];
  String? _barangay;
  bool _isLoading = false;
  bool _googlePending = false;
  int _googleRequestId = 0;
  bool _obscurePassword = true;
  int _registrationStep = 0;
  String _avatarStyle = 'person';
  Uint8List? _pendingPhoto;
  String? _pendingPhotoName;

  Map<String, bool> _passwordChecks(String v) => {
    'len': v.length >= 8,
    'upper': RegExp(r'[A-Z]').hasMatch(v),
    'lower': RegExp(r'[a-z]').hasMatch(v),
    'num': RegExp(r'[0-9]').hasMatch(v),
    'symbol': RegExp(r'[^A-Za-z0-9]').hasMatch(v),
  };

  bool _isStrongPassword(String v) => !_passwordChecks(v).values.contains(false);

  @override
  void dispose() {
    _draftTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = true}) {
    if (!mounted) return;
    isError
        ? AppToast.error(context, message)
        : AppToast.success(context, message);
  }

  String _friendlyError(Object error) {
    final rawMessage = error.toString();
    if (rawMessage.contains('missing initial state') ||
        rawMessage.contains('signInWithRedirect') ||
        rawMessage.contains('sessionStorage')) {
      return 'Google sign-in could not complete in this browser. '
          'Please sign in with your email and password instead.';
    }
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'email-already-in-use':
          return 'An account already exists for that email address. Try logging in.';
        case 'invalid-email':
          return 'Enter a valid email address.';
        case 'weak-password':
          return 'Choose a stronger password (at least 6 characters).';
        case 'operation-not-allowed':
          return 'This sign-in method is not enabled in Firebase Authentication yet.';
        case 'popup-closed-by-user':
        case 'web-context-cancelled':
          return 'Sign-in was cancelled.';
        case 'unsupported-platform':
        case 'operation-not-supported-in-this-environment':
        case 'web-storage-unsupported':
          return 'Google sign-in is not available on this device. '
              'Please use your email and password instead.';
      }
      return error.message ?? 'Registration failed. Please try again.';
    }
    if (error is StateError || error is ArgumentError) {
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    }
    return 'Something went wrong. Please try again. ($error)';
  }

  Future<void> _chooseRegistrationPhoto() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png'],
        withData: true,
      );
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.length > 3 * 1024 * 1024 || bytes.isEmpty) {
        _showMessage('Choose a JPG or PNG under 3 MB.');
        return;
      }
      setState(() {
        _pendingPhoto = bytes;
        _pendingPhotoName = file.name;
        _avatarStyle = 'photo';
      });
    } catch (error) {
      _showMessage(
        'Could not load that photo. Choose another JPG or PNG: $error',
      );
    }
  }

  Future<void> _persistRegistrationAvatar() async {
    if (_pendingPhoto == null && _avatarStyle == 'person') return;
    try {
      if (_pendingPhoto != null) {
        await PesoApiClient.uploadArtifact(
          fileName: _pendingPhotoName ?? 'profile.jpg',
          category: 'profile_photo',
          mimeType: (_pendingPhotoName ?? '').toLowerCase().endsWith('.png')
              ? 'image/png'
              : 'image/jpeg',
          bytes: _pendingPhoto!,
        );
      } else {
        await PesoApiClient.updateProfile({'avatarStyle': _avatarStyle});
      }
    } catch (error) {
      if (mounted) {
        _showMessage(
          'Account created, but the avatar could not be saved: $error. You can update it in My Account.',
        );
      }
    }
  }

  Future<void> _showPolicyDialog(String title, String body) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: SelectableText(
            body,
            style: Theme.of(dialogContext).textTheme.bodyMedium
                ?.copyWith(height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _continueToAvatar() {
    if (!_termsAccepted || !_personalDataConsent) {
      _showMessage(
        'Please agree to the Terms and Conditions, acknowledge the Privacy Notice, and consent to the processing of your submitted information.',
      );
      return;
    }
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final email = _emailController.text.trim();
    final phone = _phoneController.text.trim();
    if (firstName.isEmpty ||
        lastName.isEmpty ||
        email.isEmpty ||
        _passwordController.text.isEmpty ||
        _confirmPasswordController.text.isEmpty) {
      _showMessage(
        'Complete your name, email, password, and confirm password first.',
      );
      return;
    }
    if (!AuthService.isValidPersonName(firstName) ||
        !AuthService.isValidPersonName(lastName)) {
      _showMessage(
        'Enter a valid first and last name using letters, spaces, apostrophes, periods, or hyphens.',
      );
      return;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
      _showMessage('Enter a valid email address.');
      return;
    }
    if (phone.isNotEmpty && !AuthService.isValidPhilippineMobileNumber(phone)) {
      _showMessage(
        'Enter a valid Philippine mobile number (09XXXXXXXXX or +639XXXXXXXXX).',
      );
      return;
    }
    if (!_isStrongPassword(_passwordController.text)) {
      _showMessage('Password must be at least 8 characters and include uppercase, lowercase, number, and symbol.');
      return;
    }
    if (_passwordController.text != _confirmPasswordController.text) {
      _showMessage('Passwords do not match.');
      return;
    }
    if (_barangay == null ||
        !barangays.contains(_barangay) ||
        _addressController.text.trim().length < 5) {
      _showMessage(
        'Select your Montalban barangay and enter your complete address. PESO will verify residency.',
      );
      return;
    }
    if (_tourKey.currentState?.isShowing ?? false) {
      _tourKey.currentState?.finish();
    }
    setState(() => _registrationStep = 1);
  }

  Future<void> _registerUser() async {
    if (!_termsAccepted || !_personalDataConsent) {
      _showMessage(
        'Please agree to the Terms and Conditions, acknowledge the Privacy Notice, and consent to the processing of your submitted information.',
      );
      return;
    }
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (firstName.isEmpty ||
        lastName.isEmpty ||
        email.isEmpty ||
        password.isEmpty ||
        confirmPassword.isEmpty) {
      _showMessage(
        'First name, last name, email, password, and confirm password are required.',
      );
      return;
    }
    if (!AuthService.isValidPersonName(firstName) ||
        !AuthService.isValidPersonName(lastName)) {
      _showMessage(
        'Enter a valid first and last name using letters, spaces, apostrophes, periods, or hyphens.',
      );
      return;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
      _showMessage('Enter a valid email address.');
      return;
    }
    if (_phoneController.text.trim().isNotEmpty &&
        !AuthService.isValidPhilippineMobileNumber(_phoneController.text)) {
      _showMessage(
        'Enter a valid Philippine mobile number (09XXXXXXXXX or +639XXXXXXXXX).',
      );
      return;
    }
    if (!_isStrongPassword(password)) {
      _showMessage('Password must be at least 8 characters and include uppercase, lowercase, number, and symbol.');
      return;
    }
    if (password != confirmPassword) {
      _showMessage('Passwords do not match.');
      return;
    }

    if (_barangay == null ||
        !barangays.contains(_barangay) ||
        _addressController.text.trim().length < 5) {
      _showMessage(
        'Choose your barangay and provide your full Montalban address.',
      );
      return;
    }
    setState(() => _isLoading = true);
    try {
      final phoneNumber = _phoneController.text.trim().isEmpty
          ? ''
          : AuthService.normalizePhoneNumber(_phoneController.text);
      await AuthService.registerWithEmail(
        firstName: firstName,
        lastName: lastName,
        email: email,
        password: password,
      );
      var verificationSent = true;
      String? verificationError;
      try {
        await AuthService.sendEmailVerification();
      } catch (error) {
        verificationSent = false;
        verificationError = _friendlyError(error);
        _showMessage(
          'Your account was created, but the verification email could not be sent: $error',
        );
      }
      if (verificationSent) {
        _showMessage(
          'Verification email sent. Verify your email to continue.',
          isError: false,
        );
      }
      final consentAcceptedAt = DateTime.now().toUtc().toIso8601String();
      widget.onEmailVerificationRequired(
        RegistrationVerificationRequest(
          identity: <String, String>{
            'firstName': firstName,
            'lastName': lastName,
            'email': email,
            'phone': phoneNumber,
            'municipality': 'Montalban',
            'barangay': _barangay!,
            'address': _addressController.text.trim(),
          },
          avatarStyle: _avatarStyle,
          photoBytes: _pendingPhoto,
          photoName: _pendingPhotoName,
          verificationEmailSent: verificationSent,
          verificationEmailError: verificationError,
          termsAcceptedAt: consentAcceptedAt,
          personalDataConsentAt: consentAcceptedAt,
        ),
      );
    } catch (error) {
      _showMessage(_friendlyError(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _cancelGoogle() {
    if (!_googlePending) return;
    ++_googleRequestId;
    setState(() {
      _googlePending = false;
      _isLoading = false;
    });
    _showMessage('Google sign-in cancelled. You can try again or use email.');
  }

  Future<void> _registerWithGoogle() async {
    if (!_termsAccepted || !_personalDataConsent) {
      _showMessage(
        'Please agree to the Terms and Conditions, acknowledge the Privacy Notice, and consent to the processing of your submitted information.',
      );
      return;
    }
    if (_isLoading) return;
    if (_barangay == null ||
        !barangays.contains(_barangay) ||
        _addressController.text.trim().length < 5) {
      _showMessage(
        'Select your barangay and enter your full address before Google sign-in.',
      );
      return;
    }
    final requestId = ++_googleRequestId;
    setState(() {
      _isLoading = true;
      _googlePending = true;
    });
    try {
      await (widget.googleSignIn?.call() ?? AuthService.signInWithGoogle());
      // Closing or cancelling the popup must not navigate later.
      if (!mounted || requestId != _googleRequestId) return;
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && !user.emailVerified) {
        String? verificationError;
        try {
          await AuthService.sendEmailVerification();
        } catch (error) {
          verificationError = _friendlyError(error);
        }
        final consentAcceptedAt = DateTime.now().toUtc().toIso8601String();
        widget.onEmailVerificationRequired(
          RegistrationVerificationRequest(
            identity: _identityFromFirebaseUser(),
            avatarStyle: _avatarStyle,
            photoBytes: _pendingPhoto,
            photoName: _pendingPhotoName,
            verificationEmailSent: verificationError == null,
            termsAcceptedAt: consentAcceptedAt,
            personalDataConsentAt: consentAcceptedAt,
            verificationEmailError: verificationError,
          ),
        );
      } else if (mounted && requestId == _googleRequestId) {
        if (user != null) {
          await AuthService.ensureUserProfile(
            user,
            municipality: 'Montalban',
            barangay: _barangay,
          );
          try {
            await PesoApiClient.updateAccountResidency(
              barangay: _barangay!,
              address: _addressController.text.trim(),
            );
          } catch (_) {
            if (mounted) {
              _showMessage(
                'Signed in, but your residency details need synchronization.',
              );
            }
          }
        }
        final consentAcceptedAt = DateTime.now().toUtc().toIso8601String();
        await PesoApiClient.savePrivacyConsent(
          termsAcceptedAt: consentAcceptedAt,
          personalDataConsentAt: consentAcceptedAt,
          policyVersion: pesoPrivacyNoticeVersion,
        );
        await _persistRegistrationAvatar();
        await ApplicantDraftService.clear(
          registrationDraftScope(),
          'registration',
        );
        widget.onProceedToOnboarding(_identityFromFirebaseUser());
      }
    } catch (error) {
      if (mounted && requestId == _googleRequestId) {
        _showMessage(_friendlyError(error));
      }
    } finally {
      if (mounted && requestId == _googleRequestId) {
        setState(() {
          _isLoading = false;
          _googlePending = false;
        });
      }
    }
  }

  /// Google sign-up does not type a name, so inherit the Google profile name
  /// that AuthService stored on the Firebase account.
  Map<String, String> _identityFromFirebaseUser() {
    final user = FirebaseAuth.instance.currentUser;
    final parts = (user?.displayName ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    return <String, String>{
      'firstName': parts.isNotEmpty ? parts.first : '',
      'lastName': parts.length > 1 ? parts.sublist(1).join(' ') : '',
      'email': (user?.email ?? '').trim(),
      'phone': (user?.phoneNumber ?? '').trim(),
      'municipality': 'Montalban',
      'barangay': _barangay ?? '',
      'address': _addressController.text.trim(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final accent = context.pesoAccent;
    final nameFormatters = [
      FilteringTextInputFormatter.allow(
        RegExp(r"[\p{L}\p{M} .'-]", unicode: true),
      ),
    ];

    Widget consentTile({
      required Key? key,
      required bool value,
      required ValueChanged<bool> onChanged,
      required String title,
      required String subtitle,
    }) {
      return Material(
        key: key,
        type: MaterialType.transparency,
        child: CheckboxListTile(
          value: value,
          onChanged: _isLoading
              ? null
              : (checked) => onChanged(checked == true),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          activeColor: accent,
          checkColor: PesoTokens.textOnGreen,
          side: BorderSide(color: context.pesoTextMuted, width: 1.5),
          title: Text(
            title,
            style: PesoType.label(context).copyWith(height: 1.4),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(subtitle, style: PesoType.caption(context)),
          ),
        ),
      );
    }

    return SpotlightTour(
      key: _tourKey,
      autoStart: false,
      tourId: _registrationStep == 0
          ? 'registration-details-v1'
          : 'registration-photo-v1',
      steps: _registrationStep == 0
          ? [
              SpotlightStep(
                target: _nameTourKey,
                title: 'Enter your real name',
                description: 'Use your legal first and last names. Only appropriate letters and name punctuation are accepted.',
              ),
              SpotlightStep(
                target: _emailTourKey,
                title: 'Add an email you can access',
                description: 'We send verification to this address. Make sure the spelling is correct.',
              ),
              SpotlightStep(
                target: _barangayTourKey,
                title: 'Choose your Montalban barangay',
                description: 'Select your real barangay and complete your residential address. PESO reviews residency separately.',
              ),
              SpotlightStep(
                target: _consentTourKey,
                title: 'Read the privacy and consent notices',
                description: 'Review the Terms and Privacy Notice. The two consent checkboxes must be accepted before proceeding.',
              ),
              SpotlightStep(
                target: _actionTourKey,
                title: 'Continue to your profile photo',
                description: 'When your required information is valid, this takes you to the next registration stage.',
              ),
            ]
          : [
              SpotlightStep(
                target: _avatarTourKey,
                title: 'Choose a profile picture',
                description: 'Pick a simple avatar or upload your own profile photo. You can change it later.',
              ),
              SpotlightStep(
                target: _actionTourKey,
                title: 'Create and verify your account',
                description: 'Check your details, then create the account. Verify your email to start using PESO JobKonek.',
              ),
            ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Two-step progress: step 1 account details, step 2 profile photo.
          Row(
            children: [
              Expanded(child: _stepIndicator(accent)),
              const SizedBox(width: 8),
              Expanded(
                child: _stepIndicator(
                  _registrationStep == 1 ? accent : context.pesoBorder,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'Create your account',
            style: PesoType.pageTitle(context, compact: compact),
          ),
          const SizedBox(height: 4),
          Text(
            _registrationStep == 0
                ? 'Step 1 of 2: Your account details'
                : 'Step 2 of 2: Choose your profile image',
            style: PesoType.body(context),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: PesoButton(
              key: const Key('registration-start-spotlight'),
              label: 'Guide this form',
              icon: Icons.tips_and_updates_outlined,
              variant: PesoButtonVariant.text,
              onPressed: () =>
                  unawaited(_tourKey.currentState?.start(replay: true)),
            ),
          ),
          const SizedBox(height: 16),
          if (_registrationStep == 0) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildTextField(
                    'First name',
                    Icons.person_outline_rounded,
                    _firstNameController,
                    tourAnchorKey: _nameTourKey,
                    inputFormatters: nameFormatters,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildTextField(
                    'Last name',
                    null,
                    _lastNameController,
                    inputFormatters: nameFormatters,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildTextField(
              'Email address',
              Icons.email_outlined,
              _emailController,
              tourAnchorKey: _emailTourKey,
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 16),
            _buildTextField(
              'Phone number (optional)',
              Icons.phone_android_rounded,
              _phoneController,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ().-]')),
              ],
              helperText:
                  'Philippine numbers are automatically formatted with +63.',
            ),
            const SizedBox(height: 16),
            KeyedSubtree(
              key: _barangayTourKey,
              child: DropdownButtonFormField<String>(
                key: const Key('registration-barangay'),
                initialValue: _barangay,
                isExpanded: true,
                dropdownColor: context.pesoRaisedSurface,
                borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 15.5,
                ),
                decoration: pesoInputDecoration(
                  context,
                  label: 'Barangay (required)',
                  icon: Icons.location_on_outlined,
                  helperText: 'Your barangay in Montalban, Rizal. Selecting a barangay does not verify residency. PESO must review eligibility.',
                ),
                items: barangays
                    .map(
                      (name) =>
                          DropdownMenuItem(value: name, child: Text(name)),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _barangay = value),
              ),
            ),
            const SizedBox(height: 16),
            _buildTextField(
              'Full address in Montalban, Rizal',
              Icons.home_outlined,
              _addressController,
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: context.pesoTextMuted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Draft: $_draftStatus (encrypted on this device; passwords are never saved)',
                    style: PesoType.caption(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _buildTextField(
              'Password',
              Icons.lock_outline_rounded,
              _passwordController,
              isPassword: true,
              helperText: 'Min. 8 chars with uppercase, lowercase, number, and symbol.',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            _passwordStrengthHint(accent),
            const SizedBox(height: 16),
            _buildTextField(
              'Confirm password',
              Icons.lock_outline_rounded,
              _confirmPasswordController,
              isPassword: true,
              fieldKey: const Key('registration-confirm-password-field'),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
              decoration: BoxDecoration(
                color: context.pesoInputSurface,
                borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
                border: Border.all(color: context.pesoBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  consentTile(
                    key: _consentTourKey,
                    value: _personalDataConsent,
                    onChanged: (value) =>
                        setState(() => _personalDataConsent = value),
                    title: 'I consent to processing the personal information I submit, including sensitive information in NSRP Form 1 such as date of birth, sex, religion, education and documents, for the purposes described in the Privacy Notice.',
                    subtitle: 'AI-assisted compatibility is advisory only. Do not submit real applicant data to this unapproved prototype.',
                  ),
                  const SizedBox(height: 4),
                  consentTile(
                    key: null,
                    value: _termsAccepted,
                    onChanged: (value) =>
                        setState(() => _termsAccepted = value),
                    title: 'I agree to the Terms and Conditions and acknowledge the Privacy Notice.',
                    subtitle: 'Required before creating an account or continuing with Google.',
                  ),
                  Wrap(
                    children: [
                      PesoButton(
                        key: const Key('registration-terms-link'),
                        label: 'Read Terms and Conditions',
                        variant: PesoButtonVariant.text,
                        onPressed: _isLoading
                            ? null
                            : () => _showPolicyDialog(
                                'Terms and Conditions',
                                pesoTermsAndConditionsText,
                              ),
                      ),
                      PesoButton(
                        key: const Key('registration-privacy-link'),
                        label: 'Read Privacy Notice',
                        variant: PesoButtonVariant.text,
                        onPressed: _isLoading
                            ? null
                            : () => _showPolicyDialog(
                                'Privacy Notice',
                                pesoPrivacyNoticeText,
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (_registrationStep == 1) ...[
            KeyedSubtree(
              key: _avatarTourKey,
              child: Container(
                key: const Key('registration-avatar-choices'),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: context.pesoInputSurface,
                  borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
                  border: Border.all(color: context.pesoBorder),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 44,
                      backgroundColor: context.pesoSoftGreen,
                      backgroundImage: _pendingPhoto == null
                          ? null
                          : MemoryImage(_pendingPhoto!),
                      child: _pendingPhoto == null
                          ? Icon(
                              pesoAvatarIcon(_avatarStyle),
                              color: accent,
                              size: 42,
                            )
                          : null,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Choose an avatar or add a profile photo',
                      style: PesoType.sectionTitle(context),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'You can change this any time in your account settings.',
                      style: PesoType.caption(context),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final style in pesoAvatarStyles)
                          ChoiceChip(
                            avatar: Icon(pesoAvatarIcon(style), size: 17),
                            label: Text(style == 'person' ? 'Classic' : style),
                            selected:
                                _avatarStyle == style && _pendingPhoto == null,
                            selectedColor: context.pesoSoftGreen,
                            backgroundColor: context.pesoSurface,
                            side: BorderSide(color: context.pesoBorder),
                            labelStyle: TextStyle(
                              color: context.pesoTextPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                            onSelected: _isLoading
                                ? null
                                : (_) => setState(() {
                                    _avatarStyle = style;
                                    _pendingPhoto = null;
                                    _pendingPhotoName = null;
                                  }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    PesoButton(
                      label: _pendingPhoto == null
                          ? 'Upload a profile photo'
                          : 'Choose a different photo',
                      icon: Icons.add_a_photo_outlined,
                      variant: PesoButtonVariant.secondary,
                      onPressed: _isLoading ? null : _chooseRegistrationPhoto,
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          PesoButton(
            key: _actionTourKey,
            label: _registrationStep == 0
                ? 'Continue to profile photo'
                : 'Create account and verify email',
            loading: _isLoading && !_googlePending,
            onPressed: _isLoading
                ? null
                : (_registrationStep == 0 ? _continueToAvatar : _registerUser),
            expand: true,
            large: true,
          ),
          if (_registrationStep == 1) ...[
            const SizedBox(height: 8),
            PesoButton(
              label: 'Back to account details',
              icon: Icons.arrow_back_rounded,
              variant: PesoButtonVariant.secondary,
              onPressed: _isLoading
                  ? null
                  : () => setState(() => _registrationStep = 0),
              expand: true,
            ),
          ],
          if (_registrationStep == 0) ...[
            const SizedBox(height: 20),
            const PesoOrDivider(),
            const SizedBox(height: 20),
            if (_googlePending)
              PesoButton(
                label: 'Cancel Google sign-in / unlock form',
                icon: Icons.close_rounded,
                variant: PesoButtonVariant.secondary,
                onPressed: _cancelGoogle,
                expand: true,
              )
            else
              _GoogleShimmer(
                enabled: !_isLoading,
                child: PesoGoogleButton(
                  onPressed: _isLoading ? null : _registerWithGoogle,
                ),
              ),
          ],
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Already have an account?', style: PesoType.body(context)),
              PesoButton(
                label: 'Sign in',
                variant: PesoButtonVariant.text,
                onPressed: widget.onSwitchToLogin,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepIndicator(Color color) => AnimatedContainer(
    duration: const Duration(milliseconds: 220),
    height: 4,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(2),
    ),
  );

  Widget _buildTextField(
    String label,
    IconData? icon,
    TextEditingController controller, {
    bool isPassword = false,
    TextInputType? keyboardType,
    String? helperText,
    List<TextInputFormatter>? inputFormatters,
    GlobalKey? tourAnchorKey,
    Key? fieldKey,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      key:
          fieldKey ??
          tourAnchorKey ??
          (isPassword ? const Key('registration-password-field') : null),
      controller: controller,
      obscureText: isPassword && _obscurePassword,
      keyboardType: isPassword ? TextInputType.visiblePassword : keyboardType,
      inputFormatters: inputFormatters,
      textInputAction: isPassword ? TextInputAction.done : TextInputAction.next,
      autocorrect: false,
      enableSuggestions: !isPassword,
      enableInteractiveSelection: true,
      onChanged: onChanged,
      autofillHints: isPassword ? const [AutofillHints.newPassword] : null,
      style: TextStyle(color: context.pesoTextPrimary, fontSize: 15.5),
      decoration: pesoInputDecoration(
        context,
        label: label,
        icon: icon,
        helperText: helperText,
        suffixIcon: isPassword
            ? IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              )
            : null,
      ),
    );
  }
  Widget _passwordStrengthHint(Color accent) {
    final v = _passwordController.text;
    final checks = _passwordChecks(v);
    final score = checks.values.where((x) => x).length;
    final label = score <= 2 ? 'Weak' : score <= 4 ? 'Medium' : 'Strong';
    final color = score <= 2
        ? Colors.red.shade600
        : score <= 4
            ? Colors.orange.shade700
            : const Color(0xFF006D37);
    Widget row(String text, bool ok) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(children: [
        Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 14,
            color: ok ? const Color(0xFF006D37) : context.pesoTextMuted),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: PesoType.caption(context).copyWith(
            color: ok ? context.pesoTextSecondary : context.pesoTextMuted))),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: v.isEmpty ? 0 : score / 5, minHeight: 6,
            backgroundColor: context.pesoBorder, valueColor: AlwaysStoppedAnimation<Color>(color)))),
        const SizedBox(width: 10),
        Text(v.isEmpty ? '' : label, style: PesoType.caption(context).copyWith(color: color, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 4),
      row('At least 8 characters', checks['len']!),
      row('Uppercase letter (A-Z)', checks['upper']!),
      row('Lowercase letter (a-z)', checks['lower']!),
      row('Number (0-9)', checks['num']!),
      row('Symbol (!@#...)', checks['symbol']!),
    ]);
  }

}
