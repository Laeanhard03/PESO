import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_setup.dart';
import 'peso_api_client.dart';
import 'onboarding_draft_sync.dart';
import 'peso_auth_session.dart';
import 'peso_role_policy.dart';
import '../peso_logic/email_verification_throttle.dart';

/// Firebase Authentication adapter plus MongoDB-backed profile persistence.
/// Profile records are accessed through the authenticated PESO API.
class AuthService {
  AuthService._();

  static SharedPreferencesAsync? _verificationCooldownStorageInstance;
  static SharedPreferencesAsync get _verificationCooldownStorage =>
      _verificationCooldownStorageInstance ??= SharedPreferencesAsync();
  static const String _verificationCooldownStorageKey =
      'peso_auth_email_verification_device_cooldown';
  static final EmailVerificationThrottle _verificationEmailThrottle =
      EmailVerificationThrottle(
        readCooldownUntil: () async {
          final value = await _verificationCooldownStorage.getInt(
            _verificationCooldownStorageKey,
          );
          return value == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
        },
        writeCooldownUntil: (until) async {
          await _verificationCooldownStorage.setInt(
            _verificationCooldownStorageKey,
            until.toUtc().millisecondsSinceEpoch,
          );
        },
        clearStoredCooldown: () async {
          await _verificationCooldownStorage.remove(
            _verificationCooldownStorageKey,
          );
        },
      );

  static Future<Duration> emailVerificationResendCooldownRemaining() {
    // Firebase's abuse message is device-level, so throttle this device rather
    // than allowing another account on the same browser/device to bypass it.
    return _verificationEmailThrottle.remaining();
  }

  static String verificationErrorMessage(Object error) {
    if (error is EmailVerificationThrottleException) {
      if (error.failure == EmailVerificationThrottleFailure.requestInProgress) {
        return 'A verification email is already being requested. Wait for it to finish.';
      }
      final seconds = error.remaining.inSeconds.clamp(1, 86400);
      final wait = seconds >= 60
          ? '${(seconds + 59) ~/ 60} minute(s)'
          : '$seconds second(s)';
      return 'Please wait $wait before requesting another verification email.';
    }
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'too-many-requests':
          return 'Firebase has temporarily blocked verification requests from this device because of unusual activity. Check your inbox for an earlier verification link. If none arrived, wait before trying again; repeated requests can extend the restriction.';
        case 'network-request-failed':
          return 'A network connection problem prevented the verification email from being sent. Check your connection before trying again.';
        case 'invalid-email':
          return 'Firebase could not send a verification email to this address. Check the account email.';
      }
    }
    if (error is StateError) return error.message.toString();
    return 'We could not send the verification email. Please wait and try again later.';
  }

  static Future<void> _clearVerificationCooldown() =>
      _verificationEmailThrottle.clear();

  /// Shown when the account already has an active device session.
  static const String sessionAlreadyActiveMessage =
      'Your account is already logged in on another device. '
      'Please log out from your previous device first, or try again '
      'after 10 minutes if that device is no longer in use.';

  static FirebaseAuth get _auth {
    _requireFirebase();
    return FirebaseAuth.instance;
  }

  static void _requireFirebase() {
    if (Firebase.apps.isEmpty || !FirebaseSetup.isConfigured) {
      throw StateError(
        'Firebase is not configured yet. From the project root, run '
        '`flutterfire configure`, then enable Email/Password, Google, and Phone '
        'sign-in in Firebase Authentication.',
      );
    }
  }

  static bool isStrongPassword(String password) {
    return password.length >= 8 &&
        RegExp(r'[A-Z]').hasMatch(password) &&
        RegExp(r'[^A-Za-z0-9\s]').hasMatch(password);
  }

  static const String passwordRequirements =
      'At least 8 characters, one uppercase letter, and one special character.';

  static Future<UserCredential> registerWithEmail({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) async {
    if (!isStrongPassword(password)) {
      throw ArgumentError('Password must contain $passwordRequirements');
    }
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) throw StateError('Firebase did not return a user.');

    final fullName = '${firstName.trim()} ${lastName.trim()}'.trim();
    await user.updateDisplayName(fullName);
    return credential;
  }

  static Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return credential;
  }

  static Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('No signed-in user to verify.');
    await _verificationEmailThrottle.send(
      user.sendEmailVerification,
      isRateLimited: (error) =>
          error is FirebaseAuthException && error.code == 'too-many-requests',
    );
  }

  static Future<bool> reloadCurrentUserVerification() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('No signed-in user to verify.');
    await user.reload();
    final refreshedUser = _auth.currentUser;
    if (refreshedUser?.emailVerified != true) return false;
    // Reload updates Firebase's user object but can leave a cached ID token
    // whose email_verified claim is still false. The PESO API correctly
    // rejects that stale token with HTTP 403. Force-refresh the token before
    // onboarding, profile storage, or any other authenticated API request.
    await refreshedUser!.getIdToken(true);
    await _clearVerificationCooldown();
    return true;
  }

  /// Google OAuth client used as the ID-token audience on Android/iOS. This is
  /// the project's Web client, so Firebase can verify the returned ID token.
  static final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: const <String>['email'],
    serverClientId: '626631929262-drib1kvsb5ctgnvpk4h1qjkhbna1am9g.apps.googleusercontent.com',
  );

  static Future<UserCredential> signInWithGoogle() async {
    final provider = GoogleAuthProvider()
      ..addScope('email')
      ..setCustomParameters({'prompt': 'select_account'});

    // Web keeps the popup flow.
    if (kIsWeb) {
      return _auth.signInWithPopup(provider);
    }

    // Android/iOS use the native Google Sign-In plugin. This shares the same
    // Google account (and therefore the same Firebase UID and data) as the
    // website, and avoids the browser sessionStorage "missing initial state"
    // error from signInWithProvider.
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      GoogleSignInAccount? googleUser;
      try {
        // Clear any stale native session so the account picker works reliably.
        await _googleSignIn.signOut();
        googleUser = await _googleSignIn.signIn();
      } on PlatformException catch (error) {
        final raw = '${error.code} ${error.message ?? ''}'.toLowerCase();
        if (raw.contains('network_error') || raw.contains('7:')) {
          throw StateError('No internet connection. Check your network and try again.');
        }
        if (raw.contains('12501') || raw.contains('sign_in_canceled') || raw.contains('canceled')) {
          throw StateError('Sign-in was cancelled.');
        }
        if (raw.contains('apiexception: 10') ||
            raw.contains('developer_error') ||
            raw.contains('sign_in_failed') ||
            raw.contains('10:')) {
          // Fallback for builds whose SHA fingerprint is not yet registered.
          try {
            return await _auth.signInWithProvider(provider);
          } catch (_) {
            throw StateError(
              'Google sign-in is not set up for this app build. Add this app\'s '
              'SHA-1 and SHA-256 fingerprints in Firebase (Google sign-in), '
              'download the updated google-services.json, then reinstall the app.',
            );
          }
        }
        throw StateError(
          error.message?.trim().isNotEmpty == true
              ? error.message!.trim()
              : 'Google sign-in failed. Please try again.',
        );
      } catch (error) {
        final raw = error.toString().toLowerCase();
        if (raw.contains('sign_in_canceled') || raw.contains('canceled')) {
          throw StateError('Sign-in was cancelled.');
        }
        rethrow;
      }
      if (googleUser == null) {
        throw StateError('Sign-in was cancelled.');
      }
      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null || idToken.isEmpty) {
        try {
          return await _auth.signInWithProvider(provider);
        } catch (_) {
          throw StateError(
            'Google did not return a sign-in token. Add this app\'s SHA-1 and '
            'SHA-256 fingerprints in Firebase and enable Google sign-in, then reinstall.',
          );
        }
      }
      final credential = GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: googleAuth.accessToken,
      );
      try {
        return await _auth.signInWithCredential(credential);
      } on FirebaseAuthException {
        // Fallback when native token exchange fails on some devices/builds.
        return _auth.signInWithProvider(provider);
      }
    }

    // Fallback for other native platforms.
    return _auth.signInWithProvider(provider);
  }

  static Future<void> sendPasswordReset(String email) async {
    if (email.trim().isEmpty) {
      throw ArgumentError('Enter your email address first.');
    }
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  /// Changes a password only after Firebase verifies the existing credential.
  /// Google-only users should use their Google account security settings.
  static Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('Sign in with an email/password account first.');
    }
    if (currentPassword.isEmpty || !isStrongPassword(newPassword)) {
      throw ArgumentError(
        'Provide your current password and a new password with $passwordRequirements',
      );
    }
    final hasPasswordProvider = user.providerData.any(
      (provider) => provider.providerId == 'password',
    );
    if (!hasPasswordProvider) {
      throw StateError(
        'This account uses external sign-in. Change its password through that provider.',
      );
    }
    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
    await user.getIdToken(true);
  }

  static Future<void> signOut() async {
    OnboardingDraftSync.live.stopRetry();
    if (Firebase.apps.isNotEmpty && FirebaseSetup.isConfigured) {
      if (FirebaseAuth.instance.currentUser != null) {
        // Show "Offline" to the admin right away (best effort, quick).
        try {
          await PesoApiClient.sendPresence(online: false)
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
        // Revoke the backend single-device session, not just local storage.
        try {
          await PesoApiClient.endSession(
            sessionToken: await PesoAuthSession.sessionTokenForCurrentUser(),
          ).timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      await PesoAuthSession.clearSession();
      await FirebaseAuth.instance.signOut();
    } else {
      await PesoAuthSession.clearSession();
    }
  }

  /// Ensures this device owns the account's single active session. When the
  /// stored token already belongs to [user] and [forceRefresh] is false it is
  /// reused. Otherwise a session is claimed on the backend. If another device
  /// holds the live session, this device is signed out and
  /// [sessionAlreadyActiveMessage] is thrown so the sign-in screens can show
  /// it. Network problems defer the claim (return false) so an unavailable API
  /// never masquerades as a wrong-account block.
  static Future<bool> ensureActiveSessionForCurrentUser({
    User? user,
    bool forceRefresh = false,
  }) async {
    final current = user ??
        (Firebase.apps.isNotEmpty && FirebaseSetup.isConfigured
            ? FirebaseAuth.instance.currentUser
            : null);
    if (current == null) return false;

    final storedUid = await PesoAuthSession.getSessionUid();
    final storedToken = await PesoAuthSession.getSessionToken();
    final ownsStoredToken = storedUid == current.uid && storedToken != null && storedToken.isNotEmpty;
    if (ownsStoredToken && !forceRefresh) return true;

    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    try {
      final response = await PesoApiClient.startSession(
        previousToken: ownsStoredToken ? storedToken : null,
        platform: platform,
      );
      final token = response['sessionToken']?.toString() ?? '';
      if (token.isEmpty) return false;
      await PesoAuthSession.saveSession(token: token, uid: current.uid);
      return true;
    } on PesoApiException catch (error) {
      if (error.statusCode == 409 || error.code == 'session_already_active') {
        await PesoAuthSession.clearSession();
        try {
          await _auth.signOut();
        } catch (_) {}
        throw StateError(sessionAlreadyActiveMessage);
      }
      debugPrint('[AUTH] Session claim deferred (${error.code}).');
      return false;
    } catch (error) {
      debugPrint('[AUTH] Session claim deferred (${error.runtimeType}).');
      return false;
    }
  }

  static Future<Map<String, dynamic>> ensureUserProfile(
    User user, {
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? municipality,
    String? barangay,
    String? address,
    bool rethrowOnProfileError = false,
  }) async {
    final requestedName = ('${firstName ?? ''} ${lastName ?? ''}').trim();
    final resolvedName = _nonEmpty(
      requestedName,
      user.displayName,
      user.email?.split('@').first,
      'PESO User',
    );
    final nameParts = resolvedName.split(RegExp(r'\s+'));
    final resolvedFirstName = _nonEmpty(firstName, nameParts.first);
    final resolvedLastName = _nonEmpty(
      lastName,
      nameParts.length > 1 ? nameParts.skip(1).join(' ') : '',
    );

    // Claim this device's single active session before any profile read/write.
    // A conflict signs this device out and surfaces the exact restriction.
    await ensureActiveSessionForCurrentUser(user: user, forceRefresh: true);

    try {
      final response = await PesoApiClient.ensureProfile(
        body: <String, dynamic>{
          'firstName': resolvedFirstName,
          'lastName': resolvedLastName,
          'displayName': resolvedName,
          'phoneNumber': user.phoneNumber ?? phoneNumber ?? '',
          'municipality': ?municipality,
          'barangay': ?barangay,
          'address': ?address,
        },
      );
      final profile = response['profile'];
      if (profile is Map) {
        try {
          await OnboardingDraftSync.live.rememberProfile(
            user.uid,
            Map<String, dynamic>.from(profile),
          );
          unawaited(OnboardingDraftSync.live.resumeAfterSignIn(user.uid));
        } catch (_) {
          // Local encrypted storage failure never invalidates Firebase login.
        }
      }
      return profile is Map
          ? Map<String, dynamic>.from(profile)
          : <String, dynamic>{
              'uid': user.uid,
              'role': 'job_seeker',
              'displayName': resolvedName,
              'firstName': resolvedFirstName,
              'lastName': resolvedLastName,
            };
    } catch (error) {
      if (rethrowOnProfileError) rethrow;
      // Firebase has already created/authenticated the identity. An unavailable
      // profile API should not report a false sign-in/registration failure.
      debugPrint(
        '[AUTH] MongoDB profile bootstrap unavailable (${error.runtimeType}); deferring profile synchronization.',
      );
      return <String, dynamic>{
        'uid': user.uid,
        'email': user.email ?? '',
        'role': 'job_seeker',
        'displayName': resolvedName,
        'firstName': resolvedFirstName,
        'lastName': resolvedLastName,
        'phoneNumber': user.phoneNumber ?? phoneNumber ?? '',
      };
    }
  }

  /// Profiles are owner-scoped by the API. Arbitrary UIDs cannot be used to
  /// read another user's private profile from the client.
  static Future<Map<String, dynamic>> getUserProfile(String uid) async {
    final currentUid = await PesoAuthSession.currentUid();
    if (currentUid == null) return <String, dynamic>{};
    if (uid != currentUid) {
      throw StateError('You can only read your own PESO profile.');
    }
    final response = await PesoApiClient.getProfile();
    final profile = response['profile'];
    if (profile is Map) {
      final saved = Map<String, dynamic>.from(profile);
      try {
        await OnboardingDraftSync.live.rememberProfile(uid, saved);
        unawaited(OnboardingDraftSync.live.resumeAfterSignIn(uid));
      } catch (_) {}
      return saved;
    }
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> getCurrentUserProfile() async {
    if (!await PesoAuthSession.hasAuthenticatedSession()) {
      return <String, dynamic>{};
    }
    final response = await PesoApiClient.getProfile();
    final profile = response['profile'];
    if (profile is Map) {
      final saved = Map<String, dynamic>.from(profile);
      final uid = await PesoAuthSession.currentUid();
      if (uid != null) {
        try {
          await OnboardingDraftSync.live.rememberProfile(uid, saved);
          unawaited(OnboardingDraftSync.live.resumeAfterSignIn(uid));
        } catch (_) {}
      }
      return saved;
    }
    return <String, dynamic>{};
  }

  /// Resolve PESO application roles from the authenticated API profile.
  /// Firebase authenticates identity; MongoDB-backed API authorization decides
  /// the application role. If the API cannot be reached, fail closed.
  static Future<String> getCurrentUserRole() async {
    final uid = await PesoAuthSession.currentUid();
    if (uid == null) return 'guest';

    // Restored sessions adopt the account's persisted device session here.
    // A conflict throws so the root gate can sign this device out.
    await ensureActiveSessionForCurrentUser();

    try {
      final profile = await getUserProfile(uid);
      return normalizePesoRole(profile['role']);
    } catch (error) {
      // Never pretend that an unavailable backend returned "job_seeker".
      // That silently hides the Admin area and masks a broken Vercel API.
      // Keep the user on the sign-in screen until the trusted role lookup
      // succeeds. This grants no admin privileges without backend proof.
      debugPrint(
        '[AUTH] Trusted profile-role lookup failed (${error.runtimeType}). Sign-in navigation was not changed.',
      );
      rethrow;
    }
  }

  static Future<void> saveAccountProfile(Map<String, dynamic> updates) async {
    final uid = await PesoAuthSession.currentUid();
    if (uid == null) {
      throw StateError('You must sign in before editing a profile.');
    }

    final firstName = (updates['firstName'] as String? ?? '').trim();
    final lastName = (updates['lastName'] as String? ?? '').trim();
    if (firstName.isEmpty || lastName.isEmpty) {
      throw ArgumentError('First name and last name are required.');
    }
    final displayName = ('$firstName $lastName').trim();
    final allowed = <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'displayName': displayName,
      'phoneNumber': (updates['phoneNumber'] as String? ?? '').trim(),
      'location': (updates['location'] as String? ?? '').trim(),
      if (updates['municipality'] is String)
        'municipality': (updates['municipality'] as String).trim(),
      if (updates['barangay'] is String)
        'barangay': (updates['barangay'] as String).trim(),
      if (updates['address'] is String)
        'address': (updates['address'] as String).trim(),
      'educationLevel': (updates['educationLevel'] as String? ?? '').trim(),
      'employmentStatus': (updates['employmentStatus'] as String? ?? '').trim(),
      if (updates['municipality'] is String)
        'municipality': (updates['municipality'] as String).trim(),
      if (updates['barangay'] is String)
        'barangay': (updates['barangay'] as String).trim(),
      if (updates['address'] is String)
        'address': (updates['address'] as String).trim(),
      if (updates['professionalTitle'] is String)
        'professionalTitle': (updates['professionalTitle'] as String).trim(),
      if (updates['bio'] is String) 'bio': (updates['bio'] as String).trim(),
    };
    await PesoApiClient.updateProfile(allowed);
    final firebaseUser = Firebase.apps.isNotEmpty && FirebaseSetup.isConfigured
        ? FirebaseAuth.instance.currentUser
        : null;
    if (firebaseUser != null && firebaseUser.uid == uid) {
      await firebaseUser.updateDisplayName(displayName);
    }
  }

  /// Save the structured resume and NSRP input through the MongoDB API.
  static Future<void> saveOnboardingData({
    Map<String, dynamic>? resumeData,
    Map<String, dynamic>? pesoFormData,
    String? onboardingText,
  }) async {
    if (!await PesoAuthSession.hasAuthenticatedSession()) {
      throw StateError('Sign in before saving resume and NSRP form data.');
    }
    final uid = await PesoAuthSession.currentUid();
    if (uid == null)
      throw StateError('You must be signed in to save your forms.');
    await OnboardingDraftSync.live.save(
      uid: uid,
      data: <String, dynamic>{
        if (resumeData != null) 'resumeData': resumeData,
        if (pesoFormData != null) 'pesoFormData': pesoFormData,
        if (onboardingText != null) 'onboardingText': onboardingText,
      },
    );
  }

  static Future<void> saveAiProfile(Map<String, dynamic> aiProfile) async {
    if (!await PesoAuthSession.hasAuthenticatedSession()) {
      throw StateError('Sign in before saving an AI profile.');
    }
    await PesoApiClient.saveAiProfile(aiProfile);
  }

  static Future<void> savePreferences(Map<String, dynamic> preferences) async {
    if (!await PesoAuthSession.hasAuthenticatedSession()) return;
    await PesoApiClient.savePreferences(preferences);
  }

  static Future<void> saveAssessmentOutcomes(
    List<Map<String, dynamic>> outcomes,
  ) async {
    if (!await PesoAuthSession.hasAuthenticatedSession()) return;
    await PesoApiClient.saveOutcomes(outcomes);
  }

  static bool isValidPersonName(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.length > 80) return false;
    // Allow Unicode letters/marks plus ordinary multi-part Filipino names,
    // spaces, periods, apostrophes, and hyphens; reject digits and symbols.
    return RegExp(
      r"^[\p{L}\p{M}][\p{L}\p{M} .'-]*$",
      unicode: true,
    ).hasMatch(value);
  }

  static String? _normalizedPhilippineMobileNumber(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    // Permit common visual separators only; letters, extensions and misplaced
    // symbols are never silently stripped from a submitted contact number.
    if (!RegExp(r'^\+?[0-9\s().-]+$').hasMatch(value)) return null;
    value = value.replaceAll(RegExp(r'[\s().-]'), '');
    if (value.startsWith('00')) value = '+${value.substring(2)}';

    String nationalNumber;
    if (value.startsWith('+63')) {
      nationalNumber = value.substring(3);
    } else if (value.startsWith('+')) {
      return null; // A foreign country code is not accepted by this form.
    } else if (value.startsWith('63')) {
      nationalNumber = value.substring(2);
    } else {
      nationalNumber = value.startsWith('0') ? value.substring(1) : value;
    }

    // PH mobile numbers have ten national digits and start with 9.
    if (!RegExp(r'^9\d{9}$').hasMatch(nationalNumber)) return null;
    return '+63$nationalNumber';
  }

  static bool isValidPhilippineMobileNumber(String raw) {
    return raw.trim().isNotEmpty &&
        _normalizedPhilippineMobileNumber(raw) != null;
  }

  static String normalizePhoneNumber(String raw) {
    if (raw.trim().isEmpty) return '';
    final normalized = _normalizedPhilippineMobileNumber(raw);
    if (normalized == null) {
      throw const FormatException(
        'Enter a valid Philippine mobile number, such as 09171234567 or +639171234567.',
      );
    }
    return normalized;
  }

  static String _nonEmpty(
    String? a, [
    String? b,
    String? c,
    String? d,
    String? e,
  ]) {
    for (final value in <String?>[a, b, c, d, e]) {
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }
}
