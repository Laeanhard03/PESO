import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../peso_services/app_toast.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

import '../../peso_services/auth_service.dart';
import '../../peso_services/peso_role_policy.dart';
import '../Admin/admin_ui.dart';
import '../User/user_ui.dart';

class LoginForm extends StatefulWidget {
  final Color pesoGreen;
  final bool isLight;
  final VoidCallback onSwitchToRegister;

  /// Optional test seam for an unresolved browser popup.
  final Future<void> Function()? googleSignIn;
  final ValueChanged<String>? onEmailVerificationRequired;

  const LoginForm({
    super.key,
    required this.pesoGreen,
    required this.isLight,
    required this.onSwitchToRegister,
    this.googleSignIn,
    this.onEmailVerificationRequired,
  });

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isLoading = false;
  bool _googlePending = false;
  int _googleRequestId = 0;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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
        case 'invalid-credential':
        case 'wrong-password':
        case 'user-not-found':
          return 'The email/phone or password is incorrect.';
        case 'email-already-in-use':
          return 'An account already exists for that email address.';
        case 'invalid-email':
          return 'Enter a valid email address.';
        case 'weak-password':
          return 'Choose a stronger password (at least 6 characters).';
        case 'too-many-requests':
          return 'Too many attempts. Please wait and try again later.';
        case 'invalid-phone-number':
          return 'Enter a valid phone number in international format.';
        case 'invalid-verification-code':
          return 'That SMS verification code is incorrect.';
        case 'account-exists-with-different-credential':
          return 'This email uses another sign-in method. Try that method first.';
        case 'popup-closed-by-user':
        case 'web-context-cancelled':
          return 'Sign-in was cancelled.';
        case 'unsupported-platform':
        case 'operation-not-supported-in-this-environment':
        case 'web-storage-unsupported':
          return 'Google sign-in is not available on this device. '
              'Please use your email and password instead.';
      }
      return error.message ?? 'Authentication failed. Please try again.';
    }
    if (error is StateError || error is ArgumentError) {
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    }
    return 'Something went wrong. Please try again. ($error)';
  }

  Future<void> _loginUser() async {
    if (_emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      _showMessage('Email and password are required.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final credential = await AuthService.signInWithEmail(
        email: _emailController.text,
        password: _passwordController.text,
      );
      if (credential.user != null && !credential.user!.emailVerified) {
        widget.onEmailVerificationRequired?.call(
          credential.user!.email ?? _emailController.text.trim(),
        );
        return;
      }
      if (credential.user != null) {
        await AuthService.ensureUserProfile(credential.user!);
      }
      await _openUserArea();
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

  Future<void> _loginWithGoogle() async {
    if (_isLoading) return;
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
        widget.onEmailVerificationRequired?.call(user.email ?? '');
        return;
      }
      if (user != null) await AuthService.ensureUserProfile(user);
      await _openUserArea();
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

  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      _showMessage('Enter your email address first.');
      return;
    }
    try {
      await AuthService.sendPasswordReset(email);
      _showMessage(
        'Password reset instructions were sent if the account exists.',
        isError: false,
      );
    } catch (error) {
      _showMessage(_friendlyError(error));
    }
  }

  Future<void> _openUserArea() async {
    if (!mounted) return;

    // Firebase proves identity; the authenticated PESO API resolves the
    // MongoDB application role. If that lookup fails, AuthService fails
    // closed to a regular-user role.
    final role = await AuthService.getCurrentUserRole();
    if (!mounted) return;

    if (shouldOpenAdminArea(role)) {
      final destination = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Admin debug'),
          content: const Text(
            'Your account has administrator access. Choose which workspace to open. '
            'The server will still verify your administrator role for all protected actions.',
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
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => destination == 'admin'
              ? const AdminDashboard()
              : const UserProfile(),
        ),
      );
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const UserProfile()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;

    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in to JobKonek',
            style: PesoType.pageTitle(context, compact: compact),
          ),
          const SizedBox(height: 6),
          Text(
            'Welcome back. Use the email address you registered with.',
            style: PesoType.body(context),
          ),
          const SizedBox(height: 28),
          _buildModernTextField(
            'Email address',
            Icons.email_outlined,
            false,
            controller: _emailController,
          ),
          const SizedBox(height: 16),
          _buildModernTextField(
            'Password',
            Icons.lock_outline_rounded,
            true,
            controller: _passwordController,
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: PesoButton(
              label: 'Forgot password?',
              variant: PesoButtonVariant.text,
              onPressed: _isLoading ? null : _forgotPassword,
            ),
          ),
          const SizedBox(height: 12),
          PesoButton(
            label: 'Sign in',
            // Only the email sign-in shows a spinner; while Google is open
            // this button is simply unavailable.
            loading: _isLoading && !_googlePending,
            onPressed: _isLoading ? null : _loginUser,
            expand: true,
            large: true,
          ),
          const SizedBox(height: 20),
          const PesoOrDivider(),
          const SizedBox(height: 20),
          PesoGoogleButton(onPressed: _isLoading ? null : _loginWithGoogle),
          if (_googlePending) ...[
            const SizedBox(height: 8),
            PesoButton(
              label: 'Cancel Google sign-in / unlock form',
              icon: Icons.close_rounded,
              variant: PesoButtonVariant.text,
              onPressed: _cancelGoogle,
            ),
          ],
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('New to JobKonek?', style: PesoType.body(context)),
              PesoButton(
                label: 'Create an account',
                variant: PesoButtonVariant.text,
                onPressed: widget.onSwitchToRegister,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModernTextField(
    String label,
    IconData? icon,
    bool isPassword, {
    TextEditingController? controller,
  }) {
    return TextField(
      controller: controller,
      obscureText: isPassword && _obscurePassword,
      keyboardType: isPassword
          ? TextInputType.visiblePassword
          : TextInputType.emailAddress,
      autofillHints: isPassword
          ? const [AutofillHints.password]
          : const [AutofillHints.email],
      textInputAction: isPassword ? TextInputAction.done : TextInputAction.next,
      style: TextStyle(color: context.pesoTextPrimary, fontSize: 15.5),
      decoration: pesoInputDecoration(
        context,
        label: label,
        icon: icon,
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
      onSubmitted: isPassword ? (_) => _loginUser() : null,
    );
  }
}
