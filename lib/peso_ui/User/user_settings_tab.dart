import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../peso_services/app_toast.dart';
import '../Login_register_pages/privacy_notice.dart';

class UserSettingsTab extends StatefulWidget {
  final String selectedLanguage;
  final ValueChanged<String> onLanguageChanged;
  final bool emailNotifications;
  final ValueChanged<bool> onEmailNotificationsChanged;
  final bool appNotifications;
  final ValueChanged<bool> onAppNotificationsChanged;
  final bool darkMode;
  final ValueChanged<bool>? onDarkModeChanged;
  final bool shareNsrpProfile;
  final ValueChanged<bool>? onShareNsrpProfileChanged;
  final Future<void> Function(String currentPassword, String newPassword)?
  onChangePassword;
  final VoidCallback? onRestartResumeFlow;
  final VoidCallback? onContactSupport;
  final VoidCallback? onLogout;
  final String Function(String) translate;
  final Color primary;
  final Color textDark;
  final Color textLight;

  const UserSettingsTab({
    super.key,
    required this.selectedLanguage,
    required this.onLanguageChanged,
    required this.emailNotifications,
    required this.onEmailNotificationsChanged,
    required this.appNotifications,
    required this.onAppNotificationsChanged,
    this.darkMode = false,
    this.onDarkModeChanged,
    this.shareNsrpProfile = false,
    this.onShareNsrpProfileChanged,
    this.onChangePassword,
    this.onRestartResumeFlow,
    this.onContactSupport,
    this.onLogout,
    required this.translate,
    required this.primary,
    required this.textDark,
    required this.textLight,
  });

  @override
  State<UserSettingsTab> createState() => _UserSettingsTabState();
}

class _UserSettingsTabState extends State<UserSettingsTab> {
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _savingPassword = false;
  bool _showCurrentPassword = false;
  bool _showNewPassword = false;
  bool _showConfirmPassword = false;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submitPasswordChange() async {
    final changePassword = widget.onChangePassword;
    if (changePassword == null || _savingPassword) return;
    final currentPassword = _currentPasswordController.text;
    final newPassword = _newPasswordController.text;
    if (currentPassword.isEmpty) {
      AppToast.warning(context, 'Enter your current password.');
      return;
    }
    if (newPassword.length < 8) {
      AppToast.warning(
        context,
        'Use at least 8 characters for your new password.',
      );
      return;
    }
    if (newPassword != _confirmPasswordController.text) {
      AppToast.warning(context, 'The new passwords do not match.');
      return;
    }

    setState(() => _savingPassword = true);
    try {
      await changePassword(currentPassword, newPassword);
      if (!mounted) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      setState(() {
        _showCurrentPassword = false;
        _showNewPassword = false;
        _showConfirmPassword = false;
      });
      AppToast.success(context, 'Your password has been changed.');
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      AppToast.error(context, _firebasePasswordError(error));
    } on ArgumentError catch (error) {
      if (!mounted) return;
      AppToast.error(
        context,
        error.message?.toString() ??
            'Check the password details and try again.',
      );
    } on StateError catch (error) {
      if (!mounted) return;
      AppToast.error(context, error.message);
    } catch (error) {
      debugPrint('[SETTINGS] Password change failed: $error');
      if (!mounted) return;
      AppToast.error(
        context,
        'Password could not be changed. Check your connection and try again.',
      );
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  String _firebasePasswordError(
    FirebaseAuthException error,
  ) => switch (error.code) {
    'wrong-password' || 'invalid-credential' =>
      'Your current password was not accepted. Check it and try again.',
    'weak-password' => 'Choose a stronger password with at least 8 characters.',
    'requires-recent-login' =>
      'For your security, sign in again before changing your password.',
    _ => error.message ?? 'Password could not be changed. Please try again.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final medium = MediaQuery.sizeOf(context).width < 1024;
    final border = theme.colorScheme.outlineVariant;
    final selectedSurface = theme.brightness == Brightness.dark
        ? const Color(0xFF153A28)
        : const Color(0xFFEAF3EE);

    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? 16 : (medium ? 24 : 50)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPageHeading(context, compact),
              const SizedBox(height: 12),
              _buildSectionCard(
                context,
                title: 'Appearance',
                badge: widget.darkMode ? 'Dark Mode' : 'Light Mode',
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final darkTile = _buildAppearanceChoice(
                      context,
                      isDark: true,
                      selected: widget.darkMode,
                      surface: selectedSurface,
                      border: border,
                    );
                    final lightTile = _buildAppearanceChoice(
                      context,
                      isDark: false,
                      selected: !widget.darkMode,
                      surface: selectedSurface,
                      border: border,
                    );
                    if (constraints.maxWidth < 500) {
                      return Column(
                        children: [
                          lightTile,
                          const SizedBox(height: 7),
                          darkTile,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: lightTile),
                        const SizedBox(width: 8),
                        Expanded(child: darkTile),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              _buildSectionCard(
                context,
                title: 'Language / Wika',
                badge: widget.selectedLanguage,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final english = _buildLanguageChoice(
                      context,
                      'English',
                      'Bright & clear',
                      selectedSurface,
                      border,
                    );
                    final tagalog = _buildLanguageChoice(
                      context,
                      'Tagalog',
                      'Wikang Filipino',
                      selectedSurface,
                      border,
                    );
                    if (constraints.maxWidth < 500) {
                      return Column(
                        children: [
                          english,
                          const SizedBox(height: 7),
                          tagalog,
                          _buildTaglishOption(context),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: english),
                            const SizedBox(width: 8),
                            Expanded(child: tagalog),
                          ],
                        ),
                        _buildTaglishOption(context),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              _buildSectionCard(
                context,
                title: 'Alerts & Privacy',
                child: Column(
                  children: [
                    _buildPreferenceTile(
                      context,
                      key: const Key('settings-job-fair-alerts'),
                      title: 'Notify me on new PESO Montalban Job Fairs',
                      subtitle:
                          'In-app alerts for local PESO job-fair updates.',
                      value: widget.appNotifications,
                      onChanged: widget.onAppNotificationsChanged,
                    ),
                    Divider(height: 1, color: border),
                    _buildPreferenceTile(
                      context,
                      key: const Key('settings-email-alerts'),
                      title: 'Email Notifications',
                      subtitle:
                          'Receive relevant updates at your account email.',
                      value: widget.emailNotifications,
                      onChanged: widget.onEmailNotificationsChanged,
                    ),
                    Divider(height: 1, color: border),
                    _buildPreferenceTile(
                      context,
                      key: const Key('settings-share-nsrp-profile'),
                      title: 'Share NSRP profile with verified Rodriguez employers',
                      subtitle: 'Your preference is saved. Direct employer profile browsing is not available in this prototype.',
                      value: widget.shareNsrpProfile,
                      onChanged: widget.onShareNsrpProfileChanged,
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        key: const Key('settings-restart-resume-flow'),
                        onPressed: widget.onRestartResumeFlow,
                        icon: const Icon(Icons.restart_alt_rounded, size: 17),
                        label: const Text('Restart Resume — NSRP Flow'),
                        style: FilledButton.styleFrom(
                          backgroundColor: widget.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          minimumSize: const Size(0, 40),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _buildInformationCard(context),
              const SizedBox(height: 10),
              _buildSectionCard(
                context,
                title: 'Account & Security',
                child: Column(
                  children: [
                    ExpansionTile(
                      key: const Key('settings-change-password'),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
                      leading: _buildLeadingIcon(Icons.lock_reset_rounded),
                      title: const Text(
                        'Change Password',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: const Text('Keep your JobKonek account secure'),
                      children: [_buildPasswordForm()],
                    ),
                    Divider(height: 1, color: border),
                    const SizedBox(height: 9),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('settings-log-out'),
                        onPressed: widget.onLogout,
                        icon: const Icon(Icons.logout_rounded),
                        label: const Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Log Out'),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                          backgroundColor: theme.colorScheme.errorContainer
                              .withValues(alpha: 0.38),
                          side: BorderSide(
                            color: theme.colorScheme.error.withValues(
                              alpha: 0.22,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          alignment: Alignment.centerLeft,
                        ),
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

  Widget _buildPageHeading(BuildContext context, bool compact) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 20,
                decoration: BoxDecoration(
                  color: widget.primary,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.translate('Workspace Settings'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: compact ? 19 : 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              widget.translate(
                'Customize appearance, language, and PESO alerts',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: compact ? 10 : 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(
    BuildContext context, {
    required String title,
    required Widget child,
    String? badge,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.translate(title),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      badge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildAppearanceChoice(
    BuildContext context, {
    required bool isDark,
    required bool selected,
    required Color surface,
    required Color border,
  }) {
    final theme = Theme.of(context);
    final label = isDark ? 'Dark Mode' : 'Light Mode';
    final description = isDark ? 'Deep forest' : 'Bright & clear';
    final accent = isDark ? const Color(0xFF259A6A) : const Color(0xFFE7AA2F);
    return AnimatedContainer(
      key: Key('settings-mode-${isDark ? 'dark' : 'light'}'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? surface : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? widget.primary : border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onDarkModeChanged?.call(isDark),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  child: Icon(
                    isDark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_rounded,
                    size: 14,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        description,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    key: Key(
                      'settings-mode-selected-${isDark ? 'dark' : 'light'}',
                    ),
                    color: widget.primary,
                    size: 16,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageChoice(
    BuildContext context,
    String language,
    String description,
    Color selectedSurface,
    Color border,
  ) {
    final theme = Theme.of(context);
    final selected = widget.selectedLanguage == language;
    return AnimatedContainer(
      key: Key('settings-language-$language'),
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected
            ? selectedSurface
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? widget.primary : border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onLanguageChanged(language),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: widget.primary.withValues(alpha: 0.12),
                  child: Text(
                    language == 'English'
                        ? 'EN'
                        : language == 'Tagalog'
                        ? 'TL'
                        : 'TG',
                    style: TextStyle(
                      color: widget.primary,
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        language,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 8,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    color: widget.primary,
                    size: 14,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTaglishOption(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: TextButton(
      key: const Key('settings-language-Taglish'),
      onPressed: () => widget.onLanguageChanged('Taglish'),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        widget.selectedLanguage == 'Taglish'
            ? 'Taglish selected'
            : 'Use Taglish instead',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: widget.primary, fontWeight: FontWeight.w700),
      ),
    ),
  );

  Widget _buildPreferenceTile(
    BuildContext context, {
    required Key key,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final theme = Theme.of(context);
    return Semantics(
      toggled: value,
      label: '$title. $subtitle',
      child: InkWell(
        key: key,
        onTap: onChanged == null ? null : () => onChanged(!value),
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: widget.translate(subtitle),
                  child: Text(
                    widget.translate(title),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  color: value ? widget.primary : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: value
                        ? widget.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                child: value
                    ? const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 15,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInformationCard(BuildContext context) {
    final theme = Theme.of(context);
    final border = theme.colorScheme.outlineVariant;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            _buildDisclosureTile(
              context,
              key: const Key('settings-privacy-policy'),
              icon: Icons.verified_user_outlined,
              title: 'Privacy Policy',
              subtitle:
                  'How JobKonek collects, uses, and protects personal data',
              content: SelectableText(
                pesoPrivacyNoticeText,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
              ),
            ),
            Divider(height: 1, color: border),
            _buildDisclosureTile(
              context,
              key: const Key('settings-terms'),
              icon: Icons.description_outlined,
              title: 'Terms and Conditions',
              subtitle: 'Rules and responsibilities when using JobKonek',
              content: SelectableText(
                pesoTermsAndConditionsText,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
              ),
            ),
            Divider(height: 1, color: border),
            _buildDisclosureTile(
              context,
              key: const Key('settings-about'),
              icon: Icons.info_outline_rounded,
              title: 'About JobKonek',
              subtitle: 'Application information and service details',
              content: Text(
                'PESO JobKonek helps job seekers manage their resume and NSRP '
                'profile, explore local job opportunities, and review advisory '
                'career-readiness guidance. AI results are not hiring decisions; '
                'PESO and employers make official application and referral decisions.',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
              ),
            ),
            Divider(height: 1, color: border),
            _buildDisclosureTile(
              context,
              key: const Key('settings-help-support'),
              icon: Icons.support_agent_rounded,
              title: 'Help and Support',
              subtitle: 'Frequently asked questions and PESO assistance',
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'For account, resume, or application questions, contact PESO Montalban.',
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const Key('settings-contact-support'),
                    onPressed: widget.onContactSupport,
                    icon: const Icon(Icons.chat_outlined, size: 16),
                    label: const Text('Contact PESO'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisclosureTile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget content,
  }) {
    final theme = Theme.of(context);
    return ExpansionTile(
      key: key,
      dense: true,
      visualDensity: VisualDensity.compact,
      tilePadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 1),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      leading: _buildLeadingIcon(icon),
      title: Text(
        widget.translate(title),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      subtitle: Text(
        widget.translate(subtitle),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: 10,
        ),
      ),
      children: [content],
    );
  }

  Widget _buildLeadingIcon(IconData icon) {
    return CircleAvatar(
      radius: 13,
      backgroundColor: widget.primary.withValues(alpha: 0.1),
      child: Icon(icon, size: 14, color: widget.primary),
    );
  }

  Widget _buildPasswordForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('settings-current-password'),
          controller: _currentPasswordController,
          obscureText: !_showCurrentPassword,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(
            labelText: 'Current password',
            isDense: true,
            suffixIcon: _buildPasswordVisibilityButton(
              key: const Key('settings-toggle-current-password-visibility'),
              label: 'current password',
              visible: _showCurrentPassword,
              onPressed: () =>
                  setState(() => _showCurrentPassword = !_showCurrentPassword),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('settings-new-password'),
          controller: _newPasswordController,
          obscureText: !_showNewPassword,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
            labelText: 'New password',
            helperText: 'At least 8 characters',
            isDense: true,
            suffixIcon: _buildPasswordVisibilityButton(
              key: const Key('settings-toggle-new-password-visibility'),
              label: 'new password',
              visible: _showNewPassword,
              onPressed: () =>
                  setState(() => _showNewPassword = !_showNewPassword),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('settings-confirm-password'),
          controller: _confirmPasswordController,
          obscureText: !_showConfirmPassword,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
            labelText: 'Confirm new password',
            isDense: true,
            suffixIcon: _buildPasswordVisibilityButton(
              key: const Key('settings-toggle-confirm-password-visibility'),
              label: 'confirm password',
              visible: _showConfirmPassword,
              onPressed: () =>
                  setState(() => _showConfirmPassword = !_showConfirmPassword),
            ),
          ),
          onSubmitted: (_) => _submitPasswordChange(),
        ),
        const SizedBox(height: 9),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            key: const Key('settings-submit-password-change'),
            onPressed: _savingPassword ? null : _submitPasswordChange,
            child: Text(_savingPassword ? 'Updating...' : 'Update Password'),
          ),
        ),
      ],
    );
  }

  Widget _buildPasswordVisibilityButton({
    required Key key,
    required String label,
    required bool visible,
    required VoidCallback onPressed,
  }) => IconButton(
    key: key,
    tooltip: visible ? 'Hide $label' : 'Show $label',
    onPressed: onPressed,
    icon: Icon(
      visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
    ),
  );
}
