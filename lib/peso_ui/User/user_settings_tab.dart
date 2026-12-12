import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'user_concerns_panel.dart';

import '../../peso_models/peso_desk.dart';
import '../../peso_services/app_toast.dart';
import '../Login_register_pages/privacy_notice.dart';
import '../Onboarding/app_onboarding.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

class UserSettingsTab extends StatefulWidget {
  final String selectedLanguage;
  final ValueChanged<String> onLanguageChanged;
  final bool emailNotifications;
  final ValueChanged<bool> onEmailNotificationsChanged;
  final bool appNotifications;
  final ValueChanged<bool> onAppNotificationsChanged;
  final bool darkMode;
  final ValueChanged<bool>? onDarkModeChanged;

  /// When provided, Appearance also offers "Use system setting".
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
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

  /// Hidden by default (product decision, 2026-12-06): JobKonek has no
  /// employer module, so the "share with verified employers" preference is
  /// not shown. The saved preference and callback are kept.
  final bool showShareNsrpToggle;

  /// Hidden by default (product decision, 2026-12-06): "Contact PESO" opens
  /// the PESO chat, which is hidden across the app. Office details are shown
  /// in Help and Support instead.
  final bool showPesoChat;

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
    this.themeMode,
    this.onThemeModeChanged,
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
    this.showShareNsrpToggle = false,
    this.showPesoChat = false,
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
    final compact = MediaQuery.sizeOf(context).width < 600;
    final medium = MediaQuery.sizeOf(context).width < 1024;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : (medium ? 24 : 40),
        compact ? 18 : (medium ? 24 : 32),
        compact ? 16 : (medium ? 24 : 40),
        40,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPageHeading(context, compact),
              const SizedBox(height: 18),
              _buildSectionCard(
                context,
                title: 'Appearance',
                icon: Icons.palette_outlined,
                badge: switch (_selectedThemeMode) {
                  ThemeMode.dark => 'Dark Mode',
                  ThemeMode.system => 'System',
                  ThemeMode.light => 'Light Mode',
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _twoUp(
                      _buildAppearanceChoice(
                        context,
                        isDark: false,
                        selected: _selectedThemeMode == ThemeMode.light,
                      ),
                      _buildAppearanceChoice(
                        context,
                        isDark: true,
                        selected: _selectedThemeMode == ThemeMode.dark,
                      ),
                    ),
                    if (widget.onThemeModeChanged != null) ...[
                      const SizedBox(height: 10),
                      _buildSystemThemeChoice(context),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _buildSectionCard(
                context,
                title: 'Language / Wika',
                icon: Icons.translate_rounded,
                badge: widget.selectedLanguage,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _twoUp(
                      _buildLanguageChoice(
                        context,
                        'English',
                        'Default language',
                      ),
                      _buildLanguageChoice(
                        context,
                        'Tagalog',
                        'Wikang Filipino',
                      ),
                    ),
                    _buildTaglishOption(context),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _buildSectionCard(
                context,
                title: 'Alerts & Privacy',
                icon: Icons.notifications_none_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPreferenceTile(
                      context,
                      key: const Key('settings-job-fair-alerts'),
                      icon: Icons.event_available_outlined,
                      title: 'Notify me on new PESO Montalban Job Fairs',
                      subtitle:
                          'In-app alerts for local PESO job-fair updates.',
                      value: widget.appNotifications,
                      onChanged: widget.onAppNotificationsChanged,
                    ),
                    const SizedBox(height: 8),
                    _buildPreferenceTile(
                      context,
                      key: const Key('settings-email-alerts'),
                      icon: Icons.mail_outline_rounded,
                      title: 'Email Notifications',
                      subtitle:
                          'Receive relevant updates at your account email.',
                      value: widget.emailNotifications,
                      onChanged: widget.onEmailNotificationsChanged,
                    ),
                    if (widget.showShareNsrpToggle) ...[
                      const SizedBox(height: 8),
                      _buildPreferenceTile(
                        context,
                        key: const Key('settings-share-nsrp-profile'),
                        icon: Icons.share_outlined,
                        title: 'Share NSRP profile with verified Rodriguez employers',
                        subtitle: 'Your preference is saved. Direct employer profile browsing is not available in this prototype.',
                        value: widget.shareNsrpProfile,
                        onChanged: widget.onShareNsrpProfileChanged,
                      ),
                    ],
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        key: const Key('settings-restart-resume-flow'),
                        onPressed: widget.onRestartResumeFlow,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Restart Resume — NSRP Flow'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _buildSectionCard(
                context,
                title: 'Help & Concerns',
                icon: Icons.forum_outlined,
                child: const UserConcernsPanel(key: Key('settings-concerns')),
              ),
              const SizedBox(height: 14),
              _buildInformationCard(context),
              const SizedBox(height: 14),
              _buildSectionCard(
                context,
                title: 'Account & Security',
                icon: Icons.shield_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _optionSurface(
                      context,
                      child: Theme(
                        data: Theme.of(context)
                            .copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: const Key('settings-change-password'),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 2,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            14,
                            0,
                            14,
                            14,
                          ),
                          leading: _buildLeadingIcon(Icons.lock_reset_rounded),
                          title: _tileTitle(context, 'Change Password'),
                          subtitle: _tileSubtitle(
                            context,
                            'Keep your JobKonek account secure',
                          ),
                          children: [_buildPasswordForm()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildLogoutTile(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Two options side by side on wide screens, stacked on phones.
  Widget _twoUp(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 500) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 10), second],
        );
      }
      return Row(
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );
    },
  );

  Widget _tileTitle(BuildContext context, String text, {Color? color}) => Text(
    widget.translate(text),
    style: TextStyle(
      color: color ?? context.pesoTextPrimary,
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _tileSubtitle(BuildContext context, String text, {Color? color}) =>
      Text(
        widget.translate(text),
        style: TextStyle(
          color: color ?? context.pesoTextSecondary,
          fontSize: 12.5,
          height: 1.4,
        ),
      );

  Widget _optionSurface(
    BuildContext context, {
    required Widget child,
    bool selected = false,
    Key? key,
  }) {
    final radius = BorderRadius.circular(PesoTokens.radiusMD);
    return AnimatedContainer(
      key: key,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? context.pesoSoftGreen : context.pesoInputSurface,
        borderRadius: radius,
        border: Border.all(
          color: selected ? context.pesoAccent : context.pesoBorder,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }

  Widget _buildPageHeading(BuildContext context, bool compact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 5,
              height: compact ? 24 : 28,
              decoration: BoxDecoration(
                color: context.pesoAccent,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.translate('Workspace Settings'),
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: compact ? 22 : 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 15),
          child: Text(
            widget.translate('Customize appearance, language, and PESO alerts'),
            style: TextStyle(
              color: context.pesoTextSecondary,
              fontSize: compact ? 13.5 : 14.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionCard(
    BuildContext context, {
    required String title,
    required Widget child,
    IconData? icon,
    String? badge,
  }) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return PesoCard(
      padding: EdgeInsets.all(compact ? 16 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: context.pesoAccent),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  widget.translate(title),
                  style: TextStyle(
                    color: context.pesoTextPrimary,
                    fontSize: compact ? 16.5 : 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (badge != null)
                PesoStatusChip(label: badge, tone: PesoTone.brand, dense: true),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildAppearanceChoice(
    BuildContext context, {
    required bool isDark,
    required bool selected,
  }) {
    final label = isDark ? 'Dark Mode' : 'Light Mode';
    final description = isDark ? 'Deep forest' : 'Bright & clear';
    final tone = PesoToneColors.of(
      context,
      isDark ? PesoTone.brand : PesoTone.gold,
    );
    return _optionSurface(
      context,
      key: Key('settings-mode-${isDark ? 'dark' : 'light'}'),
      selected: selected,
      child: InkWell(
        onTap: () {
          final onThemeModeChanged = widget.onThemeModeChanged;
          if (onThemeModeChanged != null) {
            onThemeModeChanged(isDark ? ThemeMode.dark : ThemeMode.light);
          } else {
            widget.onDarkModeChanged?.call(isDark);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: tone.background,
                child: Icon(
                  isDark ? Icons.dark_mode_outlined : Icons.light_mode_rounded,
                  size: 20,
                  color: tone.foreground,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tileTitle(context, label),
                    _tileSubtitle(context, description),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  key: Key(
                    'settings-mode-selected-${isDark ? 'dark' : 'light'}',
                  ),
                  color: context.pesoAccent,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }

  ThemeMode get _selectedThemeMode =>
      widget.themeMode ?? (widget.darkMode ? ThemeMode.dark : ThemeMode.light);

  Widget _buildSystemThemeChoice(BuildContext context) {
    final selected = _selectedThemeMode == ThemeMode.system;
    final tone = PesoToneColors.of(context, PesoTone.neutral);
    return _optionSurface(
      context,
      key: const Key('settings-mode-system'),
      selected: selected,
      child: InkWell(
        onTap: () => widget.onThemeModeChanged?.call(ThemeMode.system),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: tone.background,
                child: Icon(
                  Icons.settings_suggest_outlined,
                  size: 20,
                  color: tone.foreground,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tileTitle(context, 'Use system setting'),
                    _tileSubtitle(context, 'Matches your phone or computer'),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  key: const Key('settings-mode-selected-system'),
                  color: context.pesoAccent,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageChoice(
    BuildContext context,
    String language,
    String description,
  ) {
    final selected = widget.selectedLanguage == language;
    final tone = PesoToneColors.of(
      context,
      language == 'English' ? PesoTone.brand : PesoTone.gold,
    );
    return _optionSurface(
      context,
      key: Key('settings-language-$language'),
      selected: selected,
      child: InkWell(
        onTap: () => widget.onLanguageChanged(language),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: tone.background,
                child: Text(
                  language == 'English'
                      ? 'EN'
                      : language == 'Tagalog'
                      ? 'TL'
                      : 'TG',
                  style: TextStyle(
                    color: tone.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tileTitle(context, language),
                    _tileSubtitle(context, description),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  color: context.pesoAccent,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTaglishOption(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      key: const Key('settings-language-Taglish'),
      onPressed: () => widget.onLanguageChanged('Taglish'),
      icon: Icon(
        widget.selectedLanguage == 'Taglish'
            ? Icons.check_circle_rounded
            : Icons.swap_horiz_rounded,
        size: 18,
      ),
      label: Text(
        widget.selectedLanguage == 'Taglish'
            ? 'Taglish selected'
            : 'Use Taglish instead',
      ),
    ),
  );

  Widget _buildPreferenceTile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Semantics(
      toggled: value,
      label: '$title. $subtitle',
      child: _optionSurface(
        context,
        child: InkWell(
          key: key,
          onTap: onChanged == null ? null : () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                _buildLeadingIcon(icon),
                const SizedBox(width: 12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tileTitle(context, title),
                        const SizedBox(height: 2),
                        _tileSubtitle(context, subtitle),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: Switch(value: value, onChanged: onChanged),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInformationCard(BuildContext context) {
    final bodyStyle = TextStyle(
      color: context.pesoTextSecondary,
      fontSize: 13.5,
      height: 1.55,
    );
    final tiles = [
      _buildDisclosureTile(
        context,
        key: const Key('settings-privacy-policy'),
        icon: Icons.verified_user_outlined,
        title: 'Privacy Policy',
        subtitle: 'How JobKonek collects, uses, and protects personal data',
        content: SelectableText(pesoPrivacyNoticeText, style: bodyStyle),
      ),
      _buildDisclosureTile(
        context,
        key: const Key('settings-terms'),
        icon: Icons.description_outlined,
        title: 'Terms and Conditions',
        subtitle: 'Rules and responsibilities when using JobKonek',
        content: SelectableText(pesoTermsAndConditionsText, style: bodyStyle),
      ),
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
          style: bodyStyle,
        ),
      ),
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
              style: bodyStyle,
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: context.pesoAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  // Same details as the Job Feed desk card (edited by IT Admin).
                  child: ValueListenableBuilder<PesoDeskInfo>(
                    valueListenable: PesoDeskStore.current,
                    builder: (context, desk, _) => Text(
                      [
                        desk.name,
                        '${desk.location} · ${desk.hoursLabel}',
                        if (desk.notice.isNotEmpty) desk.notice,
                      ].join('\n'),
                      style: bodyStyle.copyWith(color: context.pesoTextPrimary),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('settings-replay-intro'),
              onPressed: () => _replayIntroduction(context),
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: const Text('Replay tutorial'),
            ),
            if (widget.showPesoChat) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('settings-contact-support'),
                onPressed: widget.onContactSupport,
                icon: const Icon(Icons.chat_outlined, size: 16),
                label: const Text('Contact PESO'),
              ),
            ],
          ],
        ),
      ),
    ];
    return PesoCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) Divider(height: 1, color: context.pesoBorder),
            tiles[i],
          ],
        ],
      ),
    );
  }

  /// Shows the step-by-step app introduction again, ending with "Done".
  void _replayIntroduction(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => AppOnboarding(
          replay: true,
          onExit: (_) => Navigator.of(routeContext).pop(),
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
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: key,
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        leading: _buildLeadingIcon(icon),
        title: _tileTitle(context, title),
        subtitle: _tileSubtitle(context, subtitle),
        children: [content],
      ),
    );
  }

  Widget _buildLeadingIcon(IconData icon, {PesoTone tone = PesoTone.brand}) =>
      PesoIconBadge(icon: icon, tone: tone, size: 40);

  Widget _buildLogoutTile(BuildContext context) {
    final tone = PesoToneColors.of(context, PesoTone.danger);
    final radius = BorderRadius.circular(PesoTokens.radiusMD);
    return Material(
      color: tone.background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: tone.foreground.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('settings-log-out'),
        onTap: widget.onLogout,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _buildLeadingIcon(Icons.logout_rounded, tone: PesoTone.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tileTitle(context, 'Log Out', color: tone.foreground),
                    _tileSubtitle(
                      context,
                      'Sign out of JobKonek on this device',
                      color: tone.foreground.withValues(alpha: 0.8),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: tone.foreground),
            ],
          ),
        ),
      ),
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
