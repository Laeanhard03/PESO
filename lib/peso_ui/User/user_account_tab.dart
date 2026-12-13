import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'user_profile_avatar.dart';

import '../../peso_services/app_toast.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/auth_service.dart';

import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';

class UserAccountTab extends StatefulWidget {
  final Map<String, dynamic> profile;
  final Future<void> Function(Map<String, dynamic> updates) onSave;
  final Uint8List? photoBytes;
  final Future<void> Function()? onUploadPhoto;
  final Future<void> Function(String)? onChooseAvatar;
  final Map<String, dynamic> documents;
  final VoidCallback? onEditNsrp;
  final Future<bool> Function()? onReplaceResume;
  final VoidCallback? onCreateResume;
  final VoidCallback? onReviewAi;
  final Color primary;
  final Color textDark;
  final Color textLight;

  const UserAccountTab({
    super.key,
    required this.profile,
    required this.onSave,
    this.photoBytes,
    this.onUploadPhoto,
    this.onChooseAvatar,
    this.documents = const <String, dynamic>{},
    this.onEditNsrp,
    this.onReplaceResume,
    this.onCreateResume,
    this.onReviewAi,
    required this.primary,
    required this.textDark,
    required this.textLight,
  });

  @override
  State<UserAccountTab> createState() => _UserAccountTabState();
}

class _UserAccountTabState extends State<UserAccountTab> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstNameController;
  late final TextEditingController _lastNameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _locationController;
  late final TextEditingController _educationController;
  late final TextEditingController _employmentController;
  late final TextEditingController _addressController;
  String? _barangay;
  List<String> _barangays = const [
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
  bool _saving = false;
  bool _applicationsLoading = true;
  String? _applicationsError;
  List<Map<String, dynamic>> _myApplications = <Map<String, dynamic>>[];
  int _selectedProfileSection = 1;
  bool _editingProfile = false;

  @override
  void initState() {
    super.initState();
    _firstNameController = TextEditingController();
    _lastNameController = TextEditingController();
    _phoneController = TextEditingController();
    _locationController = TextEditingController();
    _educationController = TextEditingController();
    _employmentController = TextEditingController();
    _addressController = TextEditingController();
    _applyProfile(widget.profile);
    unawaited(_loadBarangayCatalog());
    unawaited(_loadMyApplications());
  }

  @override
  void didUpdateWidget(covariant UserAccountTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile != widget.profile) _applyProfile(widget.profile);
  }

  Future<void> _loadBarangayCatalog() async {
    try {
      final result = await PesoApiClient.getResidencyBarangays();
      final items = result['barangays'];
      if (!mounted || items is! List) return;
      final barangays = items.whereType<String>().toList();
      if (barangays.length == 11) {
        setState(() => _barangays = barangays);
      }
    } catch (_) {
      // The server validates the bundled 11-barangay fallback.
    }
  }

  void _applyProfile(Map<String, dynamic> data) {
    _firstNameController.text = data['firstName']?.toString() ?? '';
    _lastNameController.text = data['lastName']?.toString() ?? '';
    _phoneController.text = data['phoneNumber']?.toString() ?? '';
    _locationController.text = data['location']?.toString() ?? '';
    _educationController.text = data['educationLevel']?.toString() ?? '';
    _employmentController.text =
        data['employmentStatus']?.toString() ?? 'Looking for work';
    _addressController.text = data['address']?.toString() ?? '';
    final proposedBarangay = data['barangay']?.toString() ?? '';
    _barangay = _barangays.contains(proposedBarangay) ? proposedBarangay : null;
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _educationController.dispose();
    _employmentController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final supportsPassword = user.providerData.any(
      (provider) => provider.providerId == 'password',
    );
    if (!supportsPassword) {
      AppToast.warning(
        context,
        'This account uses Google or another sign-in provider. Update its password with that provider.',
      );
      return;
    }
    final current = TextEditingController();
    final newer = TextEditingController();
    final confirm = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Change password'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: current,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newer,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New password (8+ characters)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm new password',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Update password'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      if (newer.text.length < 8 || newer.text != confirm.text) {
        AppToast.error(
          context,
          'Use 8 or more characters and matching new passwords.',
        );
        return;
      }
      await AuthService.changePassword(
        currentPassword: current.text,
        newPassword: newer.text,
      );
      if (mounted) {
        AppToast.success(context, 'Your password has been changed.');
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Password change failed. Confirm your current password and retry.',
        );
      }
    } finally {
      current.dispose();
      newer.dispose();
      confirm.dispose();
    }
  }

  Future<void> _loadMyApplications({bool refresh = false}) async {
    if (refresh && mounted) {
      setState(() {
        _applicationsLoading = true;
        _applicationsError = null;
      });
    }
    try {
      final response = await PesoApiClient.listMyApplications(limit: 50);
      final records = response['applications'];
      if (!mounted) return;
      setState(() {
        _myApplications = records is List
            ? records
                  .whereType<Map>()
                  .map((row) => Map<String, dynamic>.from(row))
                  .toList()
            : <Map<String, dynamic>>[];
        _applicationsError = null;
        _applicationsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applicationsError = 'Your applications could not be loaded. Check your connection and retry.';
        _applicationsLoading = false;
      });
    }
  }

  Future<void> _showAvatarOptions() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Profile photo'),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final style in pesoAvatarStyles)
              ChoiceChip(
                label: Text(
                  style == 'person'
                      ? 'Classic'
                      : style[0].toUpperCase() + style.substring(1),
                ),
                avatar: Icon(pesoAvatarIcon(style), size: 18),
                selected:
                    (widget.profile['avatarStyle']?.toString() ?? 'person') ==
                    style,
                onSelected: widget.onChooseAvatar == null
                    ? null
                    : (_) {
                        Navigator.pop(dialogContext);
                        unawaited(widget.onChooseAvatar!(style));
                      },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          if (widget.onUploadPhoto != null)
            FilledButton.tonalIcon(
              key: const Key('upload-profile-photo'),
              onPressed: () {
                Navigator.pop(dialogContext);
                unawaited(widget.onUploadPhoto!());
              },
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Upload photo'),
            ),
        ],
      ),
    );
  }

  int get _submittedDocumentCount =>
      (widget.documents['resumeSubmitted'] == true ? 1 : 0) +
      (widget.documents['formSubmitted'] == true ? 1 : 0);

  String _profileText(Object? value) {
    if (value is List) {
      return value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .join(', ');
    }
    if (value is String) return value.trim();
    return '';
  }

  String _firstProfileText(List<String> keys, String fallback) {
    for (final key in keys) {
      final value = _profileText(widget.profile[key]);
      if (value.isNotEmpty) return value;
    }
    return fallback;
  }

  String get _fullName {
    final name = [
      _firstNameController.text.trim(),
      _lastNameController.text.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    return name.isNotEmpty
        ? name
        : widget.profile['displayName']?.toString().trim().isNotEmpty == true
        ? widget.profile['displayName'].toString().trim()
        : 'Job Seeker';
  }

  String get _addressLabel {
    final address = _addressController.text.trim();
    final barangay = _barangay?.trim() ?? '';
    final combined = [
      barangay,
      address,
    ].where((part) => part.isNotEmpty).join(', ');
    return combined.isNotEmpty
        ? combined
        : _firstProfileText(['location'], 'Add your barangay and address');
  }

  String get _educationLabel {
    final education = _educationController.text.trim();
    if (education.isNotEmpty) return education;
    return _firstProfileText([
      'educationLevel',
      'education',
      'certifications',
    ], 'Add education and certifications');
  }

  String get _targetRolesLabel => _firstProfileText([
    'targetRoles',
    'preferredOccupations',
    'preferredOccupation',
    'skills',
  ], 'Add target roles and skills');

  String get _nsrpStatusLabel {
    final residency = widget.profile['residency'];
    final status = residency is Map
        ? (residency['status']?.toString().toLowerCase() ?? '')
        : '';
    if (status == 'verified') return 'NSRP Verified';
    if (widget.documents['formSubmitted'] == true) return 'NSRP Form 1 saved';
    return 'NSRP Form 1 needed';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_barangay == null || _addressController.text.trim().length < 5) {
      AppToast.warning(
        context,
        'Choose your Montalban barangay and enter your complete residential address.',
      );
      return;
    }
    if (await _persistProfile() && mounted) {
      setState(() => _editingProfile = false);
    }
  }

  /// Pen icon on a Personal information row: edit just that detail in a
  /// small dialog (instead of leaving for the full My Account page).
  /// Target Roles & Skills come from the NSRP Form 1, so that row opens it.
  Future<void> _editInfoRow(int index) async {
    if (index == 4) {
      if (widget.onEditNsrp != null) {
        widget.onEditNsrp!();
      } else {
        setState(() => _editingProfile = true);
      }
      return;
    }
    final before = (
      _firstNameController.text,
      _lastNameController.text,
      _phoneController.text,
      _educationController.text,
      _addressController.text,
      _barangay,
    );
    final dialogFormKey = GlobalKey<FormState>();
    var saving = false;
    final title = switch (index) {
      0 => 'Edit full name',
      1 => 'Edit barangay & address',
      2 => 'Edit education & certification',
      _ => 'Edit phone number',
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) {
          Future<void> submit() async {
            if (!(dialogFormKey.currentState?.validate() ?? false)) return;
            if (index == 1 &&
                (_barangay == null || _addressController.text.trim().length < 5)) {
              AppToast.warning(
                dialogContext,
                'Choose your Montalban barangay and enter your complete address.',
              );
              return;
            }
            setDialog(() => saving = true);
            final ok = await _persistProfile();
            if (!dialogContext.mounted) return;
            if (ok) {
              Navigator.pop(dialogContext, true);
            } else {
              setDialog(() => saving = false);
            }
          }

          final fields = switch (index) {
            0 => <Widget>[
              _profileField('First name', _firstNameController,
                  requiredField: true, key: const Key('quick-edit-first-name')),
              const SizedBox(height: 12),
              _profileField('Last name', _lastNameController,
                  requiredField: true, key: const Key('quick-edit-last-name')),
            ],
            1 => <Widget>[
              DropdownButtonFormField<String>(
                key: const Key('quick-edit-barangay'),
                initialValue: _barangays.contains(_barangay) ? _barangay : null,
                isExpanded: true,
                decoration: pesoInputDecoration(
                  context,
                  label: 'Barangay (Montalban)',
                  icon: Icons.location_on_outlined,
                ),
                items: [
                  for (final item in _barangays)
                    DropdownMenuItem(value: item, child: Text(item)),
                ],
                onChanged: (value) => setDialog(() => _barangay = value),
              ),
              const SizedBox(height: 12),
              _profileField('Full residential address', _addressController,
                  requiredField: true,
                  hint: 'House no., street, purok',
                  key: const Key('quick-edit-address')),
              const SizedBox(height: 8),
              Text(
                'A complete Montalban address verifies your residency.',
                style: PesoType.caption(context),
              ),
            ],
            2 => <Widget>[
              _profileField('Highest education', _educationController,
                  hint: 'e.g. BS Information Technology',
                  key: const Key('quick-edit-education')),
            ],
            _ => <Widget>[
              _profileField('Phone number', _phoneController,
                  hint: '+639171234567', key: const Key('quick-edit-phone')),
            ],
          };
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 440,
              child: Form(
                key: dialogFormKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: fields,
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('quick-edit-save'),
                onPressed: saving ? null : submit,
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true && mounted) {
      // Cancelled: put the previous values back.
      setState(() {
        _firstNameController.text = before.$1;
        _lastNameController.text = before.$2;
        _phoneController.text = before.$3;
        _educationController.text = before.$4;
        _addressController.text = before.$5;
        _barangay = before.$6;
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  /// Save every Personal information field. Returns true when saved.
  Future<bool> _persistProfile() async {
    setState(() => _saving = true);
    try {
      await widget.onSave({
        'firstName': _firstNameController.text,
        'lastName': _lastNameController.text,
        'phoneNumber': _phoneController.text,
        'location': _locationController.text,
        'educationLevel': _educationController.text,
        'employmentStatus': _employmentController.text,
        'municipality': 'Montalban',
        'barangay': _barangay,
        'address': _addressController.text.trim(),
      });
      if (mounted) {
        AppToast.success(context, 'Your profile was saved to your account.');
      }
      return true;
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Your profile could not be saved. Check your connection and try again.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }


  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero),
        ),
        child: child,
      ),
    ),
    child: KeyedSubtree(
      key: ValueKey(_editingProfile),
      child: _editingProfile
          ? _buildExistingAccountEditor(context)
          : _buildProfileDashboard(context),
    ),
  );

  /// Content width at which the page splits into two columns.
  static const double _wideBreakpoint = 960;

  Widget _pageShell({required Widget child}) {
    final width = MediaQuery.sizeOf(context).width;
    final padding = width < 600 ? 16.0 : (width < 900 ? 24.0 : 40.0);
    return ColoredBox(
      color: context.pesoPageSurface,
      child: SingleChildScrollView(
        padding: EdgeInsets.all(padding),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _pageTitle(String title, String subtitle) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: PesoType.pageTitle(context, compact: compact)),
        const SizedBox(height: 4),
        Text(subtitle, style: PesoType.body(context)),
      ],
    );
  }

  /// Two columns on wide screens, one stacked column otherwise.
  Widget _twoColumns({
    required List<Widget> side,
    required List<Widget> main,
    double sideWidth = 360,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _wideBreakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in side) ...[item, const SizedBox(height: 16)],
              ...main,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: sideWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < side.length; i++) ...[
                    if (i > 0) const SizedBox(height: 16),
                    side[i],
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: main,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildProfileDashboard(BuildContext context) {
    final email = widget.profile['email']?.toString().trim() ?? '';
    final role = widget.profile['role']?.toString() ?? 'job_seeker';
    final isEmailVerified = widget.profile['emailVerified'] == true;
    final isPhoneVerified = widget.profile['phoneVerified'] == true;

    return _pageShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pageTitle('Profile', 'Your JobKonek account and activity'),
          const SizedBox(height: 24),
          _twoColumns(
            side: [
              _profileHero(
                email: email.isEmpty ? 'No email address' : email,
                role: role,
                isEmailVerified: isEmailVerified,
                isPhoneVerified: isPhoneVerified,
              ),
            ],
            main: [
              _profileSectionTabs(),
              const SizedBox(height: 16),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: animation.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.02),
                        end: Offset.zero,
                      ),
                    ),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_selectedProfileSection),
                  child: _selectedSectionContent(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _avatarWithEdit({required double radius}) {
    final canEdit =
        widget.onChooseAvatar != null || widget.onUploadPhoto != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: context.pesoAccent, width: 2),
          ),
          child: PesoProfileAvatar(
            radius: radius,
            style: widget.profile['avatarStyle']?.toString() ?? 'person',
            photoBytes: widget.photoBytes,
            photoUrl: widget.profile['photoURL']?.toString(),
          ),
        ),
        Positioned(
          right: -6,
          bottom: -4,
          child: Material(
            color: context.pesoSurface,
            shape: CircleBorder(side: BorderSide(color: context.pesoBorder)),
            child: IconButton(
              key: const Key('profile-avatar-edit'),
              tooltip: 'Change profile photo',
              constraints: const BoxConstraints.tightFor(width: 40, height: 40),
              padding: EdgeInsets.zero,
              onPressed: canEdit ? _showAvatarOptions : null,
              icon: Icon(
                Icons.photo_camera_outlined,
                color: context.pesoLink,
                size: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _profileHero({
    required String email,
    required String role,
    required bool isEmailVerified,
    required bool isPhoneVerified,
  }) {
    final verifiedResidency =
        widget.profile['residency'] is Map &&
        ((widget.profile['residency'] as Map)['status']
                ?.toString()
                .toLowerCase() ==
            'verified');
    final nsrpOk =
        verifiedResidency || widget.documents['formSubmitted'] == true;

    return PesoCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _avatarWithEdit(radius: 34),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PesoType.sectionTitle(context)
                          .copyWith(fontSize: 20),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PesoType.body(context).copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PesoStatusBadge(
                label: _nsrpStatusLabel,
                tone: nsrpOk ? PesoTone.success : PesoTone.warning,
                icon: verifiedResidency
                    ? Icons.verified_outlined
                    : Icons.assignment_outlined,
              ),
              PesoStatusBadge(
                label: role == 'admin' ? 'PESO staff' : 'Job seeker',
                tone: PesoTone.neutral,
                icon: Icons.person_outline_rounded,
              ),
              if (isEmailVerified)
                const PesoStatusBadge(
                  label: 'Email verified',
                  tone: PesoTone.success,
                  icon: Icons.mark_email_read_outlined,
                ),
              if (isPhoneVerified)
                const PesoStatusBadge(
                  label: 'Phone verified',
                  tone: PesoTone.success,
                  icon: Icons.phone_android_outlined,
                ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: context.pesoBorder),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _quickStat(
                  count: _submittedDocumentCount,
                  label: 'Documents',
                  icon: Icons.folder_open_outlined,
                  onTap: () => setState(() => _selectedProfileSection = 0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _quickStat(
                  count: _myApplications.length,
                  label: 'Applications',
                  icon: Icons.work_history_outlined,
                  onTap: () => setState(() => _selectedProfileSection = 0),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickStat({
    required int count,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) => Material(
    color: context.pesoRaisedSurface,
    borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
    child: InkWell(
      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: context.pesoLink, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: PesoType.sectionTitle(context)
                        .copyWith(fontSize: 20, height: 1.1),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PesoType.caption(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _profileSectionTabs() {
    const tabs = [
      ('Activity', Icons.history_rounded),
      ('Account', Icons.manage_accounts_outlined),
      ('Statistics', Icons.bar_chart_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        children: [
          for (var index = 0; index < tabs.length; index++)
            Expanded(
              child: Semantics(
                selected: _selectedProfileSection == index,
                button: true,
                child: InkWell(
                  key: Key('profile-section-${tabs[index].$1.toLowerCase()}'),
                  borderRadius: BorderRadius.circular(PesoTokens.radiusSM),
                  onTap: () => setState(() {
                    _selectedProfileSection = index;
                    _editingProfile = false;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _selectedProfileSection == index
                          ? context.pesoSurface
                          : null,
                      borderRadius: BorderRadius.circular(PesoTokens.radiusSM),
                      border: _selectedProfileSection == index
                          ? Border.all(color: context.pesoBorder)
                          : null,
                      boxShadow:
                          _selectedProfileSection == index &&
                              !context.isPesoDark
                          ? PesoTokens.shadowSM
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          tabs[index].$2,
                          size: 18,
                          color: _selectedProfileSection == index
                              ? context.pesoLink
                              : context.pesoTextMuted,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            tabs[index].$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PesoType.label(context).copyWith(
                              color: _selectedProfileSection == index
                                  ? context.pesoTextPrimary
                                  : context.pesoTextSecondary,
                            ),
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

  Widget _selectedSectionContent() {
    switch (_selectedProfileSection) {
      case 0:
        return Column(
          key: const ValueKey('profile-activity-content'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _documentsActions(),
            const SizedBox(height: 16),
            _myApplicationsSection(),
          ],
        );
      case 1:
        return _accountSection();
      case 2:
        return _statisticsSection();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _documentStatusBadges() {
    final resume = widget.documents['resumeSubmitted'] == true;
    final form = widget.documents['formSubmitted'] == true;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        PesoStatusBadge(
          label: 'Resume: ${resume ? 'Submitted' : 'Missing'}',
          tone: resume ? PesoTone.success : PesoTone.warning,
        ),
        PesoStatusBadge(
          label: 'NSRP Form 1: ${form ? 'Submitted' : 'Missing'}',
          tone: form ? PesoTone.success : PesoTone.warning,
        ),
      ],
    );
  }

  List<Widget> _documentButtons() => [
    PesoButton(
      label: 'Create resume',
      icon: Icons.description_outlined,
      variant: PesoButtonVariant.secondary,
      onPressed: widget.onCreateResume,
    ),
    PesoButton(
      label: 'Upload / replace resume',
      icon: Icons.upload_file,
      variant: PesoButtonVariant.secondary,
      onPressed: widget.onReplaceResume == null
          ? null
          : () => unawaited(widget.onReplaceResume!()),
    ),
    PesoButton(
      label: 'Complete / edit NSRP',
      icon: Icons.edit_document,
      variant: PesoButtonVariant.secondary,
      onPressed: widget.onEditNsrp,
    ),
    PesoButton(
      label: 'AI extraction & verification',
      icon: Icons.auto_awesome,
      variant: PesoButtonVariant.secondary,
      onPressed: widget.onReviewAi,
    ),
  ];

  Widget _documentsCard({bool checking = false}) => PesoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PesoSectionHeader(
          title: 'Applicant documents',
          subtitle: 'Your resume and NSRP Form 1 for PESO matching.',
          icon: Icons.folder_open_outlined,
        ),
        const SizedBox(height: 16),
        if (checking)
          Text('Checking saved documents…', style: PesoType.body(context))
        else
          _documentStatusBadges(),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: _documentButtons()),
      ],
    ),
  );

  Widget _documentsActions() => _documentsCard();

  Widget _accountSection() => Column(
    key: const ValueKey('profile-account-content'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _accountDetailsCard(),
      const SizedBox(height: 16),
      if (!_editingProfile)
        PesoButton(
          key: const Key('update-profile-information'),
          label: 'Update information',
          icon: Icons.edit_outlined,
          expand: true,
          onPressed: () => setState(() => _editingProfile = true),
        ),
    ],
  );

  Widget _accountDetailsCard() {
    final rows = <(String, String, IconData)>[
      ('Full name', _fullName, Icons.badge_outlined),
      ('Barangay & Address', _addressLabel, Icons.location_on_outlined),
      ('Education & Certification', _educationLabel, Icons.school_outlined),
      (
        'Phone number',
        _phoneController.text.trim().isEmpty
            ? 'Add your phone number'
            : _phoneController.text.trim(),
        Icons.phone_outlined,
      ),
      ('Target Roles & Skills', _targetRolesLabel, Icons.favorite_border),
    ];
    return PesoCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Personal information', style: PesoType.sectionTitle(context)),
          const SizedBox(height: 8),
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0) Divider(height: 1, color: context.pesoBorder),
            _profileInfoRow(
              label: rows[index].$1,
              value: rows[index].$2,
              icon: rows[index].$3,
              index: index,
            ),
          ],
        ],
      ),
    );
  }

  Widget _profileInfoRow({
    required String label,
    required String value,
    required IconData icon,
    required int index,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 64),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: context.pesoSoftGreen,
            borderRadius: BorderRadius.circular(PesoTokens.radiusSM),
          ),
          child: Icon(icon, color: context.pesoLink, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: PesoType.caption(context)),
                const SizedBox(height: 2),
                Text(
                  value,
                  key: Key('profile-info-value-$index'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PesoType.label(context).copyWith(
                    color: context.pesoTextPrimary,
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          key: Key('profile-info-edit-$index'),
          tooltip: 'Edit $label',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: () => unawaited(_editInfoRow(index)),
          icon: Icon(
            Icons.edit_outlined,
            color: context.pesoTextMuted,
            size: 20,
          ),
        ),
      ],
    ),
  );

  Widget _statisticsSection() {
    final completedContactCount =
        (widget.profile['emailVerified'] == true ? 1 : 0) +
        (widget.profile['phoneVerified'] == true ? 1 : 0);
    final applicationStatuses = _myApplications
        .map((item) => item['status']?.toString().toLowerCase() ?? '')
        .where((status) => status.isNotEmpty)
        .toSet()
        .length;
    final metrics = [
      (
        'Submitted documents',
        _submittedDocumentCount,
        Icons.folder_open_outlined,
        'Resume and NSRP Form 1',
      ),
      (
        'Applications',
        _myApplications.length,
        Icons.work_history_outlined,
        '$applicationStatuses different statuses',
      ),
      (
        'Verified contacts',
        completedContactCount,
        Icons.verified_user_outlined,
        'Email and phone number',
      ),
    ];
    return LayoutBuilder(
      key: const ValueKey('profile-statistics-content'),
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 640
            ? 3
            : constraints.maxWidth >= 420
            ? 2
            : 1;
        const gap = 16.0;
        final cardWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: cardWidth,
                child: PesoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PesoIconBadge(icon: metric.$3, size: 40),
                      const SizedBox(height: 16),
                      Text(
                        '${metric.$2}',
                        style: PesoType.pageTitle(context)
                            .copyWith(height: 1.0),
                      ),
                      const SizedBox(height: 6),
                      Text(metric.$1, style: PesoType.label(context)),
                      const SizedBox(height: 2),
                      Text(metric.$4, style: PesoType.caption(context)),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _photoCard({
    required String email,
    required String role,
    required bool isEmailVerified,
    required bool isPhoneVerified,
    required List<String> providers,
  }) {
    return PesoCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PesoProfileAvatar(
                radius: 30,
                style: widget.profile['avatarStyle']?.toString() ?? 'person',
                photoBytes: widget.photoBytes,
                photoUrl: widget.profile['photoURL']?.toString(),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.profile['displayName'] ?? 'Job Seeker'}',
                      style: PesoType.sectionTitle(context),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PesoType.body(context).copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text('Profile picture', style: PesoType.label(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final style in pesoAvatarStyles)
                ChoiceChip(
                  label: Text(
                    style == 'person'
                        ? 'Classic'
                        : style[0].toUpperCase() + style.substring(1),
                  ),
                  avatar: Icon(pesoAvatarIcon(style), size: 18),
                  selected: widget.profile['avatarStyle'] == style,
                  onSelected: widget.onChooseAvatar == null
                      ? null
                      : (_) => widget.onChooseAvatar!(style),
                ),
            ],
          ),
          const SizedBox(height: 12),
          PesoButton(
            key: const Key('upload-profile-photo'),
            label: 'Upload photo',
            icon: Icons.add_a_photo_outlined,
            variant: PesoButtonVariant.secondary,
            onPressed: widget.onUploadPhoto,
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: context.pesoBorder),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PesoStatusBadge(
                label: role == 'admin' ? 'Staff account' : 'Job seeker',
                tone: PesoTone.neutral,
                icon: Icons.person_outline_rounded,
              ),
              PesoStatusBadge(
                label: isEmailVerified
                    ? 'Email verified'
                    : 'Email not verified',
                tone: isEmailVerified ? PesoTone.success : PesoTone.warning,
              ),
              PesoStatusBadge(
                label: isPhoneVerified
                    ? 'Phone verified'
                    : 'Phone not verified',
                tone: isPhoneVerified ? PesoTone.success : PesoTone.warning,
              ),
              ...providers.map(
                (provider) => PesoStatusBadge(
                  label: _providerLabel(provider),
                  tone: PesoTone.info,
                  icon: Icons.login_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PesoButton(
            key: const Key('change-password'),
            label: 'Change password',
            icon: Icons.lock_reset,
            variant: PesoButtonVariant.text,
            onPressed: _changePassword,
          ),
        ],
      ),
    );
  }

  Widget _buildExistingAccountEditor(BuildContext context) {
    final email = widget.profile['email']?.toString() ?? 'No email';
    final role = widget.profile['role']?.toString() ?? 'job_seeker';
    final providerIds = widget.profile['providerIds'];
    final providers = (providerIds is List ? providerIds : const <dynamic>[])
        .map((provider) => provider.toString())
        .toSet()
        .toList();
    final isEmailVerified = widget.profile['emailVerified'] == true;
    final isPhoneVerified = widget.profile['phoneVerified'] == true;
    final width = MediaQuery.of(context).size.width;
    final residency = widget.profile['residency'];
    final residencyStatus = residency is Map
        ? (residency['status']?.toString() ?? 'Needs review')
        : 'Needs review';

    final form = PesoCard(
      padding: EdgeInsets.all(width < 700 ? 20 : 28),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PesoSectionHeader(
              title: 'Personal Information',
              subtitle: 'Keep these details current so your user dashboard reflects your real information.',
              icon: Icons.badge_outlined,
            ),
            const SizedBox(height: 24),
            _fieldRow(
              width,
              _profileField(
                'First name',
                _firstNameController,
                requiredField: true,
                key: const Key('account-first-name'),
              ),
              _profileField(
                'Last name',
                _lastNameController,
                requiredField: true,
                key: const Key('account-last-name'),
              ),
            ),
            const SizedBox(height: 16),
            _profileField(
              'Phone number',
              _phoneController,
              hint: '+639171234567',
              key: const Key('account-phone-number'),
            ),
            const SizedBox(height: 16),
            _profileField(
              'City / Municipality',
              _locationController,
              hint: 'Montalban, Rizal',
            ),
            const SizedBox(height: 24),
            Text('Montalban, Rizal residency', style: PesoType.label(context)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('account-barangay-${_barangay ?? 'unset'}'),
              initialValue: _barangays.contains(_barangay) ? _barangay : null,
              isExpanded: true,
              dropdownColor: context.pesoSurface,
              decoration: pesoInputDecoration(
                context,
                label: 'Barangay (required)',
                icon: Icons.location_on_outlined,
              ),
              items: _barangays
                  .map(
                    (item) => DropdownMenuItem(value: item, child: Text(item)),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _barangay = value),
            ),
            const SizedBox(height: 16),
            _profileField(
              'Full residential address',
              _addressController,
              requiredField: true,
              key: const Key('account-residential-address'),
            ),
            const SizedBox(height: 12),
            PesoNotice(
              tone: PesoTone.info,
              message: residencyStatus == 'verified'
                  ? switch (residency is Map ? residency['basis'] : null) {
                      'resume' =>
                        'Residency: verified. Your resume shows a Montalban (Rodriguez, Rizal) address.',
                      'profile' =>
                        'Residency: verified. Your saved address is in Montalban (Rodriguez, Rizal).',
                      _ => 'Residency: verified by PESO.',
                    }
                  : residencyStatus == 'rejected'
                  ? 'Residency: not verified by PESO. Visit the PESO office if this is a mistake.'
                  : 'Residency: not yet verified. Choose your barangay, enter your complete address and save.',
            ),
            const SizedBox(height: 24),
            _fieldRow(
              width,
              _profileField(
                'Highest education',
                _educationController,
                hint: 'e.g. BS Information Technology',
                key: const Key('account-education'),
              ),
              _profileField(
                'Employment status',
                _employmentController,
                hint: 'e.g. Looking for work',
                key: const Key('account-employment-status'),
              ),
            ),
            const SizedBox(height: 28),
            Align(
              alignment: Alignment.centerRight,
              child: PesoButton(
                key: const Key('account-save-profile'),
                label: _saving ? 'Saving…' : 'Save Profile',
                icon: Icons.save_outlined,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ),
          ],
        ),
      ),
    );

    return _pageShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: PesoButton(
              key: const Key('cancel-profile-edit'),
              label: 'Back to profile',
              icon: Icons.arrow_back_rounded,
              variant: PesoButtonVariant.text,
              onPressed: () => setState(() => _editingProfile = false),
            ),
          ),
          const SizedBox(height: 8),
          _pageTitle(
            'My Account',
            'Your details are saved to your private JobKonek profile and can be used by the matching and AI features.',
          ),
          const SizedBox(height: 24),
          _twoColumns(
            sideWidth: 380,
            side: [
              _photoCard(
                email: email,
                role: role,
                isEmailVerified: isEmailVerified,
                isPhoneVerified: isPhoneVerified,
                providers: providers,
              ),
              _documentsCard(checking: widget.documents.isEmpty),
            ],
            main: [form, const SizedBox(height: 16), _myApplicationsSection()],
          ),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: context.pesoTextMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your profile data is stored privately through the PESO API. Account role is controlled by the system and verified through the signed-in session, not by this form.',
                  style: PesoType.caption(context)
                      .copyWith(fontSize: 13, height: 1.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _myApplicationsSection() {
    return PesoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PesoSectionHeader(
            title: 'My Applications',
            subtitle: 'Applications you submitted are tied to this signed-in account.',
            icon: Icons.work_history_outlined,
            trailing: IconButton(
              tooltip: 'Refresh applications',
              onPressed: _applicationsLoading
                  ? null
                  : () => _loadMyApplications(refresh: true),
              icon: Icon(Icons.refresh_rounded, color: context.pesoTextMuted),
            ),
          ),
          const SizedBox(height: 16),
          if (_applicationsLoading)
            const Column(
              children: [
                PesoSkeleton(height: 72, radius: PesoTokens.radiusMD),
                SizedBox(height: 12),
                PesoSkeleton(height: 72, radius: PesoTokens.radiusMD),
              ],
            )
          else if (_applicationsError != null)
            PesoErrorState(
              title: 'Could not load your applications',
              message: _applicationsError!,
              onRetry: () => _loadMyApplications(refresh: true),
            )
          else if (_myApplications.isEmpty)
            const PesoEmptyState(
              icon: Icons.work_outline_rounded,
              title: 'No applications yet',
              message: 'No submitted applications yet. When you apply to a job, it will appear here.',
            )
          else
            for (final application in _myApplications)
              _applicationTile(application),
        ],
      ),
    );
  }

  /// Display-only colour for a status word; the status itself is unchanged.
  PesoTone _applicationTone(String status) {
    final s = status.toLowerCase();
    if (s.contains('reject') || s.contains('declin')) return PesoTone.danger;
    if (s.contains('hired') || s.contains('accept') || s.contains('match')) {
      return PesoTone.success;
    }
    if (s.contains('action') || s.contains('need')) return PesoTone.warning;
    if (s.contains('review') || s.contains('interview')) return PesoTone.info;
    return PesoTone.neutral;
  }

  Widget _applicationTile(Map<String, dynamic> application) {
    final title = (application['jobTitle'] ?? 'Job application').toString();
    final employer = (application['employer'] ?? '').toString().trim();
    final status = (application['status'] ?? 'submitted').toString().trim();
    final statusWords = status.replaceAll('_', ' ');
    final statusLabel = statusWords.isEmpty
        ? 'Submitted'
        : '${statusWords[0].toUpperCase()}${statusWords.substring(1)}';
    final submittedAt = DateTime.tryParse(
      application['submittedAt']?.toString() ?? '',
    )?.toLocal();
    final dateLabel = submittedAt == null
        ? 'Submission date unavailable'
        : 'Submitted ${submittedAt.year}-${submittedAt.month.toString().padLeft(2, '0')}-${submittedAt.day.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.pesoRaisedSurface,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
        border: Border.all(color: context.pesoBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PesoIconBadge(icon: Icons.business_center_outlined, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: PesoType.label(context)
                      .copyWith(color: context.pesoTextPrimary, fontSize: 15),
                ),
                if (employer.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    employer,
                    style: PesoType.body(context).copyWith(fontSize: 14),
                  ),
                ],
                const SizedBox(height: 2),
                Text(dateLabel, style: PesoType.caption(context)),
                const SizedBox(height: 8),
                PesoStatusBadge(
                  label: statusLabel,
                  tone: _applicationTone(status),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldRow(double width, Widget first, Widget second) {
    if (width < 650) {
      return Column(children: [first, const SizedBox(height: 16), second]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 16),
        Expanded(child: second),
      ],
    );
  }

  Widget _profileField(
    String label,
    TextEditingController controller, {
    bool requiredField = false,
    String? hint,
    Key? key,
  }) {
    return TextFormField(
      key: key,
      controller: controller,
      style: TextStyle(color: context.pesoTextPrimary, fontSize: 15),
      validator: requiredField
          ? (value) => value == null || value.trim().isEmpty
                ? '$label is required.'
                : null
          : null,
      decoration: pesoInputDecoration(context, label: label, hintText: hint),
    );
  }

  String _providerLabel(String provider) {
    switch (provider) {
      case 'google.com':
        return 'Google sign-in';
      case 'phone':
        return 'SMS sign-in';
      case 'password':
        return 'Email and password';
      default:
        return provider;
    }
  }
}
