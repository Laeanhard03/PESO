import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'user_profile_avatar.dart';

import '../../peso_services/app_toast.dart';
import '../../peso_services/peso_api_client.dart';
import '../../peso_services/auth_service.dart';

import '../Reusable_Designs/peso_premium_ui.dart';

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
  bool _profileHovered = false;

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
        setState(() => _editingProfile = false);
        AppToast.success(context, 'Your profile was saved to your account.');
      }
    } catch (error) {
      if (mounted) {
        AppToast.error(
          context,
          'Your profile could not be saved. Check your connection and try again.',
        );
      }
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

  Widget _buildProfileDashboard(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padding = width < 600 ? 12.0 : (width < 900 ? 24.0 : 50.0);
    final email = widget.profile['email']?.toString().trim() ?? '';
    final role = widget.profile['role']?.toString() ?? 'job_seeker';
    final isEmailVerified = widget.profile['emailVerified'] == true;
    final isPhoneVerified = widget.profile['phoneVerified'] == true;

    return SingleChildScrollView(
      padding: EdgeInsets.all(padding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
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
                  Text(
                    'Profile',
                    style: TextStyle(
                      color: widget.textDark,
                      fontSize: width < 600 ? 19 : 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  'Your JobKonek account and activity',
                  style: TextStyle(color: widget.textLight, fontSize: 11),
                ),
              ),
              const SizedBox(height: 12),
              _profileHero(
                email: email.isEmpty ? 'No email address' : email,
                role: role,
                isEmailVerified: isEmailVerified,
                isPhoneVerified: isPhoneVerified,
              ),
              const SizedBox(height: 12),
              _profileSectionTabs(),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: animation.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.035),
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
        ),
      ),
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
    final compact = MediaQuery.sizeOf(context).width < 600;

    return MouseRegion(
      onEnter: (_) {
        if (!_profileHovered) setState(() => _profileHovered = true);
      },
      onExit: (_) {
        if (_profileHovered) setState(() => _profileHovered = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 14 : 16),
        decoration: BoxDecoration(
          color: const Color(0xFFFCFEFD),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFFFFF), Color(0xFFF7FBF9)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _profileHovered
                ? const Color(0xFF9CD8BE)
                : const Color(0xFFDCE9E1),
          ),
          boxShadow: [
            BoxShadow(
              color: widget.primary.withValues(
                alpha: _profileHovered ? 0.12 : 0.06,
              ),
              blurRadius: _profileHovered ? 18 : 10,
              offset: Offset(0, _profileHovered ? 6 : 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: widget.primary, width: 1.5),
                      ),
                      child: PesoProfileAvatar(
                        radius: compact ? 27 : 29,
                        style:
                            widget.profile['avatarStyle']?.toString() ??
                            'person',
                        photoBytes: widget.photoBytes,
                      ),
                    ),
                    Positioned(
                      right: -2,
                      bottom: -1,
                      child: Material(
                        color: const Color(0xFFE0F4EA),
                        shape: const CircleBorder(),
                        child: IconButton(
                          key: const Key('profile-avatar-edit'),
                          tooltip: 'Change profile photo',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                            width: 25,
                            height: 25,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed:
                              widget.onChooseAvatar == null &&
                                  widget.onUploadPhoto == null
                              ? null
                              : _showAvatarOptions,
                          icon: Icon(
                            Icons.camera_alt_outlined,
                            color: widget.primary,
                            size: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.textDark,
                          fontSize: compact ? 15 : 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.textLight,
                          fontSize: compact ? 10 : 11,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          _profileStatusChip(
                            _nsrpStatusLabel,
                            verifiedResidency ||
                                    widget.documents['formSubmitted'] == true
                                ? widget.primary
                                : Colors.orange.shade700,
                            icon: verifiedResidency
                                ? Icons.verified_outlined
                                : Icons.assignment_outlined,
                          ),
                          _profileStatusChip(
                            role == 'admin' ? 'PESO staff' : 'Job seeker',
                            widget.primary,
                            icon: Icons.person_outline_rounded,
                          ),
                          if (isEmailVerified)
                            _profileStatusChip(
                              'Email verified',
                              widget.primary,
                              icon: Icons.mark_email_read_outlined,
                            ),
                          if (isPhoneVerified)
                            _profileStatusChip(
                              'Phone verified',
                              widget.primary,
                              icon: Icons.phone_android_outlined,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                _quickStat(
                  count: _submittedDocumentCount,
                  label: 'Documents',
                  icon: Icons.folder_open_outlined,
                  onTap: () => setState(() => _selectedProfileSection = 0),
                ),
                _quickStat(
                  count: _myApplications.length,
                  label: 'Applications',
                  icon: Icons.work_history_outlined,
                  onTap: () => setState(() => _selectedProfileSection = 0),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileStatusChip(
    String label,
    Color color, {
    required IconData icon,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.15)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 10, color: color),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _quickStat({
    required int count,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF16744F), Color(0xFF075C46)],
          ),
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1B0E6648),
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 14),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.arrow_forward_rounded,
              color: Colors.white70,
              size: 11,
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
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFFCFEFD),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFDCE9E1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x09173E31),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          for (var index = 0; index < tabs.length; index++)
            Expanded(
              child: InkWell(
                key: Key('profile-section-${tabs[index].$1.toLowerCase()}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  _selectedProfileSection = index;
                  _editingProfile = false;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: _selectedProfileSection == index
                        ? const LinearGradient(
                            colors: [Color(0xFF16744F), Color(0xFF07966B)],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: _selectedProfileSection == index
                        ? const [
                            BoxShadow(
                              color: Color(0x20116C4B),
                              blurRadius: 5,
                              offset: Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          tabs[index].$2,
                          size: 13,
                          color: _selectedProfileSection == index
                              ? Colors.white
                              : widget.textLight,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tabs[index].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _selectedProfileSection == index
                                ? Colors.white
                                : widget.textDark,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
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
          children: [
            _documentsActions(),
            const SizedBox(height: 12),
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

  Widget _documentsActions() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFDCE9E1)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Applicant documents',
          style: TextStyle(
            color: widget.textDark,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Resume: ${widget.documents['resumeSubmitted'] == true ? 'Submitted' : 'Missing'}'
          '  ·  NSRP Form 1: ${widget.documents['formSubmitted'] == true ? 'Submitted' : 'Missing'}',
          style: TextStyle(color: widget.textLight, height: 1.4, fontSize: 11),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: widget.onCreateResume,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Create resume'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onReplaceResume == null
                  ? null
                  : () => unawaited(widget.onReplaceResume!()),
              icon: const Icon(Icons.upload_file),
              label: const Text('Upload / replace resume'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onEditNsrp,
              icon: const Icon(Icons.edit_document),
              label: const Text('Complete / edit NSRP'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onReviewAi,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('AI extraction & verification'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _accountSection() => Column(
    key: const ValueKey('profile-account-content'),
    children: [
      _accountDetailsCard(),
      const SizedBox(height: 10),
      if (!_editingProfile)
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('update-profile-information'),
            onPressed: () => setState(() => _editingProfile = true),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Update information'),
            style: FilledButton.styleFrom(
              backgroundColor: widget.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
        ),
      const SizedBox(height: 8),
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
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDCE9E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Personal information',
            style: TextStyle(
              color: widget.textDark,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0) const Divider(height: 1),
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
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFFE2F4EC),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: widget.primary, size: 15),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(color: widget.textLight, fontSize: 9),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                key: Key('profile-info-value-$index'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.textDark,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: Key('profile-info-edit-$index'),
          tooltip: 'Edit $label',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 34, height: 36),
          padding: EdgeInsets.zero,
          onPressed: () => setState(() => _editingProfile = true),
          icon: Icon(Icons.edit_outlined, color: widget.textLight, size: 15),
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
        final columns = constraints.maxWidth >= 700
            ? 3
            : constraints.maxWidth >= 440
            ? 2
            : 1;
        const gap = 9.0;
        final cardWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: cardWidth,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: const Color(0xFFDCE9E1)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(metric.$3, color: widget.primary, size: 20),
                      const SizedBox(height: 9),
                      Text(
                        '${metric.$2}',
                        style: TextStyle(
                          color: widget.primary,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        metric.$1,
                        style: TextStyle(
                          color: widget.textDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        metric.$4,
                        style: TextStyle(
                          color: widget.textLight,
                          fontSize: 9.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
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
    final padding = width < 700 ? 20.0 : 50.0;
    final residency = widget.profile['residency'];
    final residencyStatus = residency is Map
        ? (residency['status']?.toString() ?? 'Needs review')
        : 'Needs review';

    return SingleChildScrollView(
      padding: EdgeInsets.all(padding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PesoPageHeader(
                title: 'My Account',
                description: 'Your details are saved to your private JobKonek profile and can be used by the matching and AI features.',
                eyebrow: 'Personal workspace',
                icon: Icons.account_circle_outlined,
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('cancel-profile-edit'),
                  onPressed: () => setState(() => _editingProfile = false),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back to profile'),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFDCE9E1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Applicant documents',
                      style: TextStyle(
                        color: widget.textDark,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.documents.isEmpty
                          ? 'Checking saved documents…'
                          : 'Resume: ${widget.documents['resumeSubmitted'] == true ? 'Submitted' : 'Missing'}'
                                '  ·  NSRP Form 1: ${widget.documents['formSubmitted'] == true ? 'Submitted' : 'Missing'}',
                      style: TextStyle(color: widget.textLight, height: 1.5),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: widget.onCreateResume,
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('Create resume'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onReplaceResume == null
                              ? null
                              : () => unawaited(widget.onReplaceResume!()),
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Upload / replace resume'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onEditNsrp,
                          icon: const Icon(Icons.edit_document),
                          label: const Text('Complete / edit NSRP'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onReviewAi,
                          icon: const Icon(Icons.auto_awesome),
                          label: const Text('AI extraction & verification'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFFFFF), Color(0xFFF0F8F3)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFDCE9E1)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x10173E31),
                      blurRadius: 22,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PesoProfileAvatar(
                          radius: 27,
                          style:
                              widget.profile['avatarStyle']?.toString() ??
                              'person',
                          photoBytes: widget.photoBytes,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${widget.profile['displayName'] ?? 'Job Seeker'}',
                                style: TextStyle(
                                  color: widget.textDark,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                email,
                                style: TextStyle(
                                  color: widget.textLight,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Choose your profile picture',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: widget.textDark,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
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
                        OutlinedButton.icon(
                          key: const Key('upload-profile-photo'),
                          onPressed: widget.onUploadPhoto,
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: const Text('Upload photo'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _statusChip(
                          role == 'admin' ? 'Staff account' : 'Job seeker',
                          widget.primary,
                        ),
                        _statusChip(
                          isEmailVerified
                              ? 'Email verified'
                              : 'Email not verified',
                          isEmailVerified ? Colors.green : Colors.orange,
                        ),
                        _statusChip(
                          isPhoneVerified
                              ? 'Phone verified'
                              : 'Phone not verified',
                          isPhoneVerified ? Colors.green : Colors.orange,
                        ),
                        ...providers.map(
                          (provider) => _statusChip(
                            _providerLabel(provider),
                            Colors.blueGrey,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('change-password'),
                onPressed: _changePassword,
                icon: const Icon(Icons.lock_reset),
                label: const Text('Change password'),
              ),
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(width < 700 ? 20 : 30),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFDCE9E1)),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Personal Information',
                        style: TextStyle(
                          color: widget.textDark,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Keep these details current so your user dashboard reflects your real information.',
                        style: TextStyle(color: widget.textLight, height: 1.45),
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
                      const SizedBox(height: 16),
                      Text(
                        'Montalban, Rizal residency',
                        style: TextStyle(
                          color: widget.textDark,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'account-barangay-${_barangay ?? 'unset'}',
                        ),
                        initialValue: _barangays.contains(_barangay)
                            ? _barangay
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Barangay (required)',
                          border: OutlineInputBorder(),
                        ),
                        items: _barangays
                            .map(
                              (item) => DropdownMenuItem(
                                value: item,
                                child: Text(item),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _barangay = value),
                      ),
                      const SizedBox(height: 12),
                      _profileField(
                        'Full residential address',
                        _addressController,
                        requiredField: true,
                        key: const Key('account-residential-address'),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Residency status: $residencyStatus. PESO verifies residency separately; a dropdown is not proof.',
                        style: TextStyle(color: widget.textLight, height: 1.5),
                      ),
                      const SizedBox(height: 16),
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
                      const SizedBox(height: 26),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          key: const Key('account-save-profile'),
                          onPressed: _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Saving…' : 'Save Profile'),
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 19,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _myApplicationsSection(),
              const SizedBox(height: 18),
              Text(
                'Your profile data is stored privately through the PESO API. Account role is controlled by the system and verified through the signed-in session, not by this form.',
                style: TextStyle(
                  color: widget.textLight,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _myApplicationsSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCE9E1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D173E31),
            blurRadius: 18,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.work_history_outlined,
                color: widget.primary,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'My Applications',
                  style: TextStyle(
                    color: widget.textDark,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh applications',
                onPressed: _applicationsLoading
                    ? null
                    : () => _loadMyApplications(refresh: true),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          Text(
            'Applications you submitted are tied to this signed-in account.',
            style: TextStyle(
              color: widget.textLight,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          if (_applicationsLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_applicationsError != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _applicationsError!,
                    style: TextStyle(color: widget.textLight),
                  ),
                ),
                TextButton(
                  onPressed: () => _loadMyApplications(refresh: true),
                  child: const Text('Retry'),
                ),
              ],
            )
          else if (_myApplications.isEmpty)
            Text(
              'No submitted applications yet. When you apply to a job, it will appear here.',
              style: TextStyle(color: widget.textLight, height: 1.5),
            )
          else
            for (final application in _myApplications)
              _applicationTile(application),
        ],
      ),
    );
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
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3EBE6)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: widget.primary.withValues(alpha: 0.10),
          child: Icon(Icons.business_center_outlined, color: widget.primary),
        ),
        title: Text(
          title,
          style: TextStyle(color: widget.textDark, fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (employer.isNotEmpty) Text(employer),
              const SizedBox(height: 4),
              Text(dateLabel),
              const SizedBox(height: 6),
              _statusChip(statusLabel, widget.primary),
            ],
          ),
        ),
        isThreeLine: true,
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
      validator: requiredField
          ? (value) => value == null || value.trim().isEmpty
                ? '$label is required.'
                : null
          : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
    );
  }

  Widget _statusChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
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
