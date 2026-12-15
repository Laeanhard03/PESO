import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app_install_mode.dart';
import 'auth_service.dart';
import 'onboarding_preferences.dart';
import 'onboarding_draft_sync.dart';
import 'peso_api_client.dart';
import 'peso_auth_session.dart';
import '../peso_ui/Landingpage/landingpage_ui.dart';
import '../peso_ui/Login_register_pages/auth_ui.dart';
import '../peso_ui/Login_register_pages/signed_out_home.dart';
import '../peso_ui/Admin/admin_ui.dart';
import '../peso_ui/User/user_ui.dart';
import '../peso_ui/Onboarding/app_onboarding.dart';
import '../peso_ui/Onboarding/peso_splash_screen.dart';

/// The root route must wait for Firebase to hydrate persisted auth state.
/// Back within a workspace preserves Firebase authentication; only explicit logout revokes it.
class AuthSessionGate extends StatefulWidget {
  const AuthSessionGate({super.key});

  @override
  State<AuthSessionGate> createState() => _AuthSessionGateState();
}

class _AuthSessionGateState extends State<AuthSessionGate> {
  Widget? _destination;
  String? _problem;
  bool _loading = true;

  /// The installed app keeps a short branded splash, but never blocks longer
  /// than needed once the session is ready. The website in a browser has no
  /// splash and keeps its plain loading indicator.
  static const Duration _minimumSplash = Duration(milliseconds: 1500);
  final bool _inApp = AppInstallMode.isInstalledApp;
  late bool _splashShownLongEnough = !_inApp;
  Timer? _splashTimer;

  @override
  void initState() {
    super.initState();
    if (_inApp) {
      _splashTimer = Timer(_minimumSplash, () {
        if (mounted) setState(() => _splashShownLongEnough = true);
      });
    }
    unawaited(_resolve());
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    super.dispose();
  }

  /// Signed-out visitors of the installed app (Android, or the Home Screen
  /// web app) see the three-step guide after every splash, then sign in; the
  /// app has no public website pages. Browser visitors go straight to the
  /// public website.
  Future<Widget> _signedOutDestination() async {
    if (!AppInstallMode.isInstalledApp) return const LandingPage();
    return AppOnboarding(onExit: _finishOnboarding);
  }

  void _switchToUserWorkspace() {
    if (!mounted) return;
    setState(() {
      _destination = UserProfile(onSwitchToAdmin: _switchToAdminWorkspace);
    });
  }

  void _switchToAdminWorkspace() {
    if (!mounted) return;
    setState(() {
      _destination = AdminDashboard(onSwitchToUser: _switchToUserWorkspace);
    });
  }

  void _finishOnboarding(OnboardingExit exit) {
    unawaited(OnboardingPreferences.markSeen());
    if (!mounted) return;
    setState(() {
      _destination = switch (exit) {
        OnboardingExit.createAccount => const AuthPage(initialIsLogin: false),
        OnboardingExit.signIn => const AuthPage(),
        OnboardingExit.browse => signedOutHome(),
      };
    });
  }

  Future<void> _resolve() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _problem = null;
    });
    if (Firebase.apps.isEmpty) {
      // The website opens its landing page at once, as it always has.
      final destination = _inApp
          ? await _signedOutDestination()
          : const LandingPage();
      if (mounted) {
        setState(() {
          _destination = destination;
          _loading = false;
        });
      }
      return;
    }
    try {
      // authStateChanges waits for the browser's durable Firebase session to
      // initialize, unlike checking currentUser synchronously at first paint.
      final user = await FirebaseAuth.instance.authStateChanges().first.timeout(
        const Duration(seconds: 15),
      );
      if (!mounted) return;
      if (user == null) {
        final destination = await _signedOutDestination();
        if (!mounted) return;
        setState(() {
          _destination = destination;
          _loading = false;
        });
        return;
      }
      if (!user.emailVerified) {
        setState(() {
          _destination = const AuthPage(resumePendingVerification: true);
          _loading = false;
        });
        return;
      }
      final role = await AuthService.getCurrentUserRole();
      if (!mounted) return;
      unawaited(OnboardingDraftSync.live.resumeAfterSignIn(user.uid));
      setState(() {
        _destination = role == 'admin'
            ? AdminDashboard(onSwitchToUser: _switchToUserWorkspace)
            : UserProfile(onSwitchToAdmin: _switchToAdminWorkspace);
        _loading = false;
      });
    } on PesoApiException catch (error) {
      if (!mounted) return;
      // An expired or superseded device session must re-authenticate instead
      // of restoring a workspace the backend will keep rejecting.
      if (error.code == 'peso_session_expired' ||
          error.code == 'peso_session_invalid') {
        await _signOutForSessionEnd();
        return;
      }
      // Preserve Firebase credentials. Never interpret an unreachable role
      // API as a logout or as evidence that this identity is an applicant.
      setState(() {
        _problem =
            'Your account is still signed in, but the PESO service could '
            'not restore your workspace. Check your connection and retry.';
        _loading = false;
      });
    } on StateError {
      if (!mounted) return;
      // Another device holds the single active session for this account.
      await _signOutForSessionEnd();
    } catch (_) {
      if (!mounted) return;
      // Preserve Firebase credentials. Never interpret an unreachable role
      // API as a logout or as evidence that this identity is an applicant.
      setState(() {
        _problem =
            'Your account is still signed in, but the PESO service could '
            'not restore your workspace. Check your connection and retry.';
        _loading = false;
      });
    }
  }

  /// Ends a session that the backend no longer accepts (expired, superseded,
  /// or claimed by another device) and returns to the signed-out entry point.
  Future<void> _signOutForSessionEnd() async {
    try {
      await AuthService.signOut();
    } catch (_) {
      try {
        await PesoAuthSession.clearSession();
      } catch (_) {}
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
    if (!mounted) return;
    final destination = await _signedOutDestination();
    if (!mounted) return;
    setState(() {
      _destination = destination;
      _problem = null;
      _loading = false;
    });
  }

  Future<void> _switchAccount() async {
    try {
      await AuthService.signOut();
      if (!mounted) return;
      setState(() {
        _destination = signedOutHome();
        _problem = null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _problem = 'Could not sign out. Check your connection and retry.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget? ready = _loading
        ? null
        : (_problem == null ? _destination : null);
    if (!_inApp) {
      // Website in a browser: no splash. The branded loader matches the HTML
      // loader in web/index.html, so the hand-off is seamless, and the page
      // fades in instead of popping.
      final Widget web = _loading
          ? const _WebLoadingScreen()
          : ready ?? _problemScreen();
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: KeyedSubtree(
          key: ValueKey<Object>(_loading ? 'loading' : web.runtimeType),
          child: web,
        ),
      );
    }
    final Widget screen =
        (_loading || (ready != null && !_splashShownLongEnough))
        ? const PesoSplashScreen()
        : ready ?? _problemScreen();
    // Fade-through: the splash fades away while the next screen fades in
    // and settles from a slight zoom.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.035, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey<Object>(
          screen is PesoSplashScreen ? 'splash' : screen.runtimeType,
        ),
        child: screen,
      ),
    );
  }

  Widget _problemScreen() {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off_rounded, size: 44),
                const SizedBox(height: 16),
                Text(
                  _problem ?? 'Could not restore your session.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _resolve,
                  child: const Text('Retry connection'),
                ),
                TextButton(
                  onPressed: _switchAccount,
                  child: const Text('Sign out and use another account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Website loading state while a saved sign-in is restored. Mirrors the
/// HTML loader (logo, name, sliding brand bar) instead of a bare spinner.
class _WebLoadingScreen extends StatelessWidget {
  const _WebLoadingScreen();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: dark ? const Color(0xFF0E1512) : const Color(0xFFF1F8F4),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF006D37).withValues(alpha: 0.18),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  'lib/assets/peso_app_icon.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'PESO JobKonek',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: dark ? const Color(0xFFE7F2EB) : const Color(0xFF00321A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Loading your workspace…',
              style: TextStyle(
                fontSize: 13,
                color: dark ? const Color(0xFFA9BDB1) : const Color(0xFF4B5B52),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 168,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  color: const Color(0xFF006D37),
                  backgroundColor: dark
                      ? const Color(0xFF1F3328)
                      : const Color(0xFFD5EADD),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
