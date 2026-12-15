import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../peso_logic/account_activity.dart';
import '../../peso_services/app_toast.dart';

import '../../peso_services/peso_api_client.dart';
import '../Reusable_Designs/design_tokens.dart';
import '../Reusable_Designs/peso_components.dart';
import '../Reusable_Designs/peso_theme.dart';
import 'admin_applicant_document_viewer.dart';
import 'admin_document_delete.dart';
import 'admin_models.dart';

/// Admin manages Firebase Authentication accounts joined with MongoDB PESO profiles.
class AdminUserManagementSection extends StatefulWidget {
  const AdminUserManagementSection({super.key});
  @override
  State<AdminUserManagementSection> createState() =>
      _AdminUserManagementSectionState();
}

class _AdminUserManagementSectionState
    extends State<AdminUserManagementSection> {
  static const int _pageSize = 100;
  final TextEditingController _searchController = TextEditingController();
  final List<Map<String, dynamic>> _users = [];
  final List<Map<String, dynamic>> _applications = [];
  String? _nextPageToken;
  String? _error;
  bool? _profileStoreReady;
  bool? _firebaseAuthSyncAvailable;
  bool _loading = true;
  bool _loadingMore = false;
  Timer? _presenceRefreshTimer;
  bool _presenceRefreshing = false;
  final Set<String> _busyUsers = <String>{};

  // Map of uid -> application data for merged user+application fields
  Map<String, Map<String, dynamic>> _userApplicationMap = {};

  @override
  void initState() {
    super.initState();
    _loadUsers(reset: true);
    _presenceRefreshTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(_refreshPresence()),
    );
  }

  @override
  void dispose() {
    _presenceRefreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshPresence() async {
    if (!mounted ||
        _loading ||
        _loadingMore ||
        _presenceRefreshing ||
        _users.isEmpty) {
      return;
    }
    _presenceRefreshing = true;
    try {
      final targetCount = _users.length;
      final latest = <String, Map<String, dynamic>>{};
      String? pageToken;
      var fetched = 0;
      while (mounted && fetched < targetCount) {
        final remaining = targetCount - fetched;
        final pageLimit = remaining < _pageSize ? remaining : _pageSize;
        final response = await PesoApiClient.adminListUsers(
          limit: pageLimit,
          pageToken: pageToken,
        );
        final rows = response['users'];
        if (rows is! List || rows.isEmpty) break;
        for (final item in rows.whereType<Map>()) {
          final user = Map<String, dynamic>.from(item);
          final uid = _text(user['uid']);
          if (uid.isNotEmpty) latest[uid] = user;
        }
        fetched += rows.length;
        final next = response['nextPageToken'];
        pageToken = next is String && next.isNotEmpty ? next : null;
        if (pageToken == null) break;
      }

      if (!mounted || latest.isEmpty) return;
      setState(() {
        for (final user in _users) {
          final fresh = latest[_text(user['uid'])];
          if (fresh == null) continue;
          user['online'] = fresh['online'] == true;
          user['lastSeenAt'] = fresh['lastSeenAt'];
        }
      });
    } catch (error) {
      debugPrint(
        '[ADMIN_USERS] Presence refresh unavailable: ' +
            (error is PesoApiException ? error.code : 'network'),
      );
    } finally {
      _presenceRefreshing = false;
    }
  }

  Future<void> _loadUsers({required bool reset}) async {
    setState(() {
      if (reset) {
        _loading = true;
        _users.clear();
        _userApplicationMap.clear();
        _nextPageToken = null;
        _profileStoreReady = null;
        _firebaseAuthSyncAvailable = null;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        if (mounted) {
          setState(
            () => _error = 'Sign in with your administrator Google account to load registered accounts.',
          );
        }
        return;
      }
      final response = await PesoApiClient.adminListUsers(
        limit: _pageSize,
        pageToken: reset ? null : _nextPageToken,
      );
      final loaded = (response['users'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (!mounted) return;
      setState(() {
        if (reset) _users.clear();
        _users.addAll(loaded);
        _nextPageToken = response['nextPageToken'] as String?;
        _profileStoreReady = response['mongoDbConnected'] == true;
        _firebaseAuthSyncAvailable =
            response['authProviderMutationsAvailable'] == true;
        if (!reset) _buildApplicationMap();
      });
      // After loading users, load applications and build map
      if (reset) {
        await _loadApplications();
      }
    } on PesoApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
      debugPrint('[ADMIN_USERS] API load failed: ${error.code}');
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Could not load accounts from the PESO API. Check the backend and MongoDB configuration, then retry.',
        );
      }
      debugPrint('[ADMIN_USERS] API load failed: $error');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadApplications() async {
    try {
      final response = await PesoApiClient.adminListApplications(
        limit: _pageSize,
      );
      final records = response['applications'] as List<dynamic>? ?? const [];
      final loaded = records
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (!mounted) return;
      setState(() {
        _applications.clear();
        _applications.addAll(loaded);
        _buildApplicationMap();
      });
    } catch (error) {
      if (!mounted) return;
      // User Management must still load when a separate applications query fails.
      _applications.clear();
      _buildApplicationMap();
      debugPrint(
        '[ADMIN_APPLICATIONS] API load failed: ${error is PesoApiException ? error.code : 'unavailable'}',
      );
    } finally {
      // _loading is managed by _loadUsers; just ensure state is consistent
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _buildApplicationMap() {
    _userApplicationMap = {};
    for (final user in _users) {
      final uid = _text(user['uid']);
      if (uid.isEmpty) continue;

      // Owner UID takes precedence. Legacy email-only records are usable
      // only when that normalized email maps to exactly one registered UID.
      final email = _text(user['email']).trim().toLowerCase();
      final uniquelyIdentifiedByEmail =
          email.isNotEmpty &&
          _users
                  .where(
                    (entry) =>
                        _text(entry['email']).trim().toLowerCase() == email,
                  )
                  .length ==
              1;
      final owned = _applications.where((candidate) {
        final knownUid =
            [candidate['applicantUid'], candidate['userUid'], candidate['uid']]
                .map((value) => _text(value).trim())
                .firstWhere((value) => value.isNotEmpty, orElse: () => '');
        if (knownUid.isNotEmpty) return knownUid == uid;
        return uniquelyIdentifiedByEmail &&
            _text(candidate['applicantEmail']).trim().toLowerCase() == email;
      }).toList();
      owned.sort(
        (a, b) => _text(b['createdAt']).compareTo(_text(a['createdAt'])),
      );
      final Map<String, dynamic>? app = owned.isEmpty ? null : owned.first;

      if (app != null) {
        _userApplicationMap[uid] = {
          'barangay': _text(user['barangay']).isNotEmpty
              ? _text(user['barangay'])
              : _text(user['location']),
          'targetJob': _targetJob(user, fallback: app),
          'registeredDate': _text(app['createdAt']).isNotEmpty
              ? _text(app['createdAt'])
              : _text(user['createdAt']),
          'yearsExperience': _text(user['yearsExperience']),
          'matchStatus': _matchStatusOf(user),
        };
      } else {
        // No application found for this user
        _userApplicationMap[uid] = {
          'barangay': _text(user['barangay']).isNotEmpty
              ? _text(user['barangay'])
              : _text(user['location']),
          'targetJob': _targetJob(user),
          'registeredDate': _text(user['createdAt']),
          'yearsExperience': _text(user['yearsExperience']),
          'matchStatus': _matchStatusOf(user),
        };
      }
    }
  }

  String _text(Object? value) => value?.toString() ?? '';

  String _displayDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;

    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  // _friendlyError, _displayName, _profileUpdate, _updateUser, _editUser,
  // _protected, _toggleDisabled, _deleteUser, _toast remain unchanged from original
  // (omitted for brevity - they are the same as in the original file)

  String _friendlyError(PesoApiException error) {
    if (error.code == 'admin_required' || error.code == 'unauthenticated') {
      return 'This action requires a PESO admin role stored in MongoDB.';
    }
    if (error.code == 'mongodb_not_ready') {
      return 'The PESO API is reachable, but MongoDB is not connected. Configure backend/.env and Atlas Network Access.';
    }
    return error.message;
  }

  String _displayName(Map<String, dynamic> user) {
    final name = _text(user['displayName']).trim();
    if (name.isNotEmpty) return name;
    final combined =
        '${_text(user['firstName']).trim()} ${_text(user['lastName']).trim()}';
    return combined.trim().isNotEmpty
        ? combined.trim()
        : _text(user['email']).ifEmpty('Unnamed account');
  }

  List<Map<String, dynamic>> get _filtered {
    final query = _searchController.text.trim().toLowerCase();
    return _users
        .where(
          (user) =>
              _matchFilter == null || _matchStatusOf(user) == _matchFilter,
        )
        .where(
          (user) =>
              query.isEmpty ||
              _displayName(user).toLowerCase().contains(query) ||
              _text(user['email']).toLowerCase().contains(query) ||
              _text(user['uid']).toLowerCase().contains(query),
        )
        .toList();
  }

  /// Shown status filter: null = all, or 'matched' / 'low_qualification' /
  /// 'pending'.
  String? _matchFilter;

  /// The applicant's latest match result, saved by the server each time the
  /// app ranks all jobs against the saved NSRP Form 1 and resume.
  String _matchStatusOf(Map<String, dynamic> user) {
    final status = _text(user['matchStatus']);
    if (status == 'matched' || status == 'low_qualification') return status;
    if (status == 'not_matched') return 'low_qualification';
    return 'pending';
  }

  Widget _matchFilterChips() {
    int count(String status) =>
        _users.where((user) => _matchStatusOf(user) == status).length;
    Widget chip(String? value, String label) => ChoiceChip(
      key: ValueKey<String>('admin-match-filter-${value ?? 'all'}'),
      label: Text(value == null ? label : '$label (${count(value)})'),
      selected: _matchFilter == value,
      onSelected: (_) => setState(() => _matchFilter = value),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(null, 'All'),
        chip('matched', 'Matched'),
        chip('low_qualification', 'Low qualification'),
        chip('pending', 'Pending check'),
      ],
    );
  }

  Map<String, dynamic> _profileUpdate(
    Map<String, dynamic> user, {
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? location,
    String? educationLevel,
    String? employmentStatus,
    String? professionalTitle,
    String? bio,
  }) {
    final first = firstName ?? _text(user['firstName']);
    final last = lastName ?? _text(user['lastName']);
    return <String, dynamic>{
      'firstName': first,
      'lastName': last,
      'displayName': '$first $last'.trim(),
      'phoneNumber': phoneNumber ?? _text(user['phoneNumber']),
      'location': location ?? _text(user['location']),
      'educationLevel': educationLevel ?? _text(user['educationLevel']),
      'employmentStatus': employmentStatus ?? _text(user['employmentStatus']),
      'professionalTitle':
          professionalTitle ?? _text(user['professionalTitle']),
      'bio': bio ?? _text(user['bio']),
    };
  }

  Future<void> _updateUser(
    Map<String, dynamic> user,
    Map<String, dynamic> payload, {
    required String successMessage,
  }) async {
    final uid = _text(user['uid']);
    if (uid.isEmpty || _busyUsers.contains(uid)) return;
    setState(() {
      _busyUsers.add(uid);
      _error = null;
    });
    try {
      final response = await PesoApiClient.adminUpdateProfile(uid, payload);
      final serverUser = response['user'];
      if (!mounted) return;
      final index = _users.indexWhere((item) => _text(item['uid']) == uid);
      if (index >= 0) {
        final updated = Map<String, dynamic>.from(_users[index])
          ..addAll(payload);
        if (serverUser is Map) {
          updated.addAll(Map<String, dynamic>.from(serverUser));
        }
        setState(() => _users[index] = updated);
      }
      _toast(successMessage);
    } on PesoApiException catch (error) {
      if (mounted) _toast(_friendlyError(error), error: true);
      debugPrint('[ADMIN_USERS] API profile update failed: ${error.code}');
    } catch (error) {
      if (mounted) {
        _toast(
          'Could not update this profile. Check the PESO API and retry.',
          error: true,
        );
      }
      debugPrint('[ADMIN_USERS] API profile update failed: $error');
    } finally {
      if (mounted) setState(() => _busyUsers.remove(uid));
    }
  }

  Future<void> _viewUser(Map<String, dynamic> user) async {
    final uid = _text(user['uid']).trim();
    if (uid.isEmpty) return;
    final values = <String, String>{
      'Account': _displayName(user),
      'Email': _text(user['email']),
      'Phone': _text(user['phoneNumber']),
      'Municipality': _text(user['municipality']).ifEmpty('Not supplied'),
      'Barangay': _text(user['barangay'])
          .ifEmpty(_text(user['location']).ifEmpty('Not supplied')),
      'Address': _text(user['address']).ifEmpty('Not supplied'),
      'Residency verification': _text(user['residencyStatus'])
          .ifEmpty('Pending review'),
      'Preferred job': _text(user['professionalTitle']).ifEmpty('Not supplied'),
      'Role': _text(user['role']),
      'Account access': user['disabled'] == true ? 'Disabled' : 'Active',
      'Registered': _displayDate(_text(user['createdAt'])),
    };
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Applicant record'),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 64).clamp(250.0, 520.0),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: values.entries
                  .map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SelectableText(
                        '${entry.key}: ${entry.value}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              AdminApplicantDocumentViewer.open(
                context,
                uid: uid,
                applicantName: _displayName(user),
                kind: 'resume',
              );
            },
            icon: const Icon(Icons.description_outlined),
            label: const Text('Resume'),
          ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              AdminApplicantDocumentViewer.open(
                context,
                uid: uid,
                applicantName: _displayName(user),
                kind: 'nsrp',
              );
            },
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('NSRP Form 1'),
          ),
        ],
      ),
    );
  }

  Future<void> _editUser(Map<String, dynamic> user) async {
    if (_protected(user)) return;
    const fields = <String, String>{
      'firstName': 'First name',
      'lastName': 'Last name',
      'phoneNumber': 'Phone number',
      'location': 'Location / barangay',
      'educationLevel': 'Education level',
      'employmentStatus': 'Employment status',
      'professionalTitle': 'Professional title',
      'bio': 'Bio',
    };
    final controllers = <String, TextEditingController>{
      for (final key in fields.keys)
        key: TextEditingController(text: _text(user[key])),
    };
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit user profile'),
        content: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 96)
              .clamp(240.0, 560.0)
              .toDouble(),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in fields.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextFormField(
                        controller: controllers[entry.key],
                        keyboardType: entry.key == 'email'
                            ? TextInputType.emailAddress
                            : entry.key == 'phoneNumber'
                            ? TextInputType.phone
                            : TextInputType.text,
                        maxLines: entry.key == 'bio' ? 3 : 1,
                        decoration: InputDecoration(
                          labelText: entry.value,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        validator: (value) {
                          final text = (value ?? '').trim();
                          if ((entry.key == 'firstName' ||
                                  entry.key == 'lastName' ||
                                  entry.key == 'email') &&
                              text.isEmpty) {
                            return '${entry.value} is required.';
                          }
                          if (entry.key == 'email' &&
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(text)) {
                            return 'Enter a valid email.';
                          }
                          return null;
                        },
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Role and account ID are protected and cannot be edited here.',
                      style: PesoType.caption(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () {
              if (formKey.currentState?.validate() != true) return;
              Navigator.pop(dialogContext, <String, String>{
                for (final entry in controllers.entries)
                  entry.key: entry.value.text.trim(),
              });
            },
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save changes'),
          ),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (result == null || !mounted) return;
    await _updateUser(
      user,
      _profileUpdate(
        user,
        firstName: result['firstName'],
        lastName: result['lastName'],
        phoneNumber: result['phoneNumber'],
        location: result['location'],
        educationLevel: result['educationLevel'],
        employmentStatus: result['employmentStatus'],
        professionalTitle: result['professionalTitle'],
        bio: result['bio'],
      ),
      successMessage: 'User information updated.',
    );
  }

  Future<void> _showAdminAdder() async {
    final candidates = _users
        .where(
          (user) =>
              !_protected(user) &&
              user['disabled'] != true &&
              user['deletionPending'] != true &&
              user['profileMissing'] != true,
        )
        .toList();
    if (_profileStoreReady != true || candidates.isEmpty) {
      _toast(
        'No eligible registered users are available to promote.',
        error: true,
      );
      return;
    }
    final uid = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add administrator'),
        content: SizedBox(
          width: 440,
          height: 350,
          child: ListView.builder(
            itemCount: candidates.length,
            itemBuilder: (_, index) {
              final candidate = candidates[index];
              return ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(_displayName(candidate)),
                subtitle: Text(_text(candidate['email'])),
                onTap: () =>
                    Navigator.pop(dialogContext, _text(candidate['uid'])),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || uid == null) return;
    final matches = _users.where((user) => _text(user['uid']) == uid);
    if (matches.isNotEmpty) await _promoteUser(matches.first);
  }

  Future<void> _promoteUser(Map<String, dynamic> user) async {
    final uid = _text(user['uid']);
    if (uid.isEmpty ||
        _protected(user) ||
        _busyUsers.contains(uid) ||
        user['disabled'] == true ||
        user['deletionPending'] == true ||
        user['profileMissing'] == true) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Grant administrator access?'),
        content: Text(
          'Promote ${_displayName(user)} (${_text(user['email'])}) to PESO administrator? '
          'This grants access to private applicants, admin tools and account management. '
          'Only promote a trusted person with an existing verified account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Grant admin access'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyUsers.add(uid));
    try {
      final response = await PesoApiClient.adminPromoteUser(uid);
      final updated = response['user'];
      if (!mounted) return;
      final index = _users.indexWhere(
        (account) => _text(account['uid']) == uid,
      );
      if (index >= 0 && updated is Map) {
        setState(
          () =>
              _users[index] = Map<String, dynamic>.from(_users[index])
                ..addAll(Map<String, dynamic>.from(updated)),
        );
      }
      _toast(
        'Administrator access granted. The user can select Admin on next login.',
      );
    } on PesoApiException catch (error) {
      if (mounted) _toast(_friendlyError(error), error: true);
    } catch (_) {
      if (mounted) {
        _toast(
          'Could not grant administrator access. Please retry.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busyUsers.remove(uid));
    }
  }

  bool _protected(Map<String, dynamic> user) =>
      isProtectedAdminAccountMutation(
        user,
        currentUid: FirebaseAuth.instance.currentUser?.uid,
      );

  Future<void> _toggleDisabled(Map<String, dynamic> user) async {
    if (_protected(user)) return;
    final uid = _text(user['uid']);
    if (uid.isEmpty || _busyUsers.contains(uid)) return;
    final disabled = user['disabled'] != true;
    setState(() {
      _busyUsers.add(uid);
      _error = null;
    });
    try {
      final response = await PesoApiClient.adminSetDisabled(
        uid,
        disabled: disabled,
      );
      final serverUser = response['user'];
      final index = _users.indexWhere((item) => _text(item['uid']) == uid);
      if (index >= 0 && mounted) {
        final updated = Map<String, dynamic>.from(_users[index])
          ..['disabled'] = disabled;
        if (serverUser is Map) {
          updated.addAll(Map<String, dynamic>.from(serverUser));
        }
        setState(() => _users[index] = updated);
      }
      if (mounted) {
        _toast(disabled ? 'PESO access disabled.' : 'PESO access restored.');
      }
    } on PesoApiException catch (error) {
      if (mounted) _toast(_friendlyError(error), error: true);
    } catch (error) {
      if (mounted) {
        _toast(
          'Could not change PESO access. Check the PESO API.',
          error: true,
        );
      }
      debugPrint('[ADMIN_USERS] API status update failed: $error');
    } finally {
      if (mounted) setState(() => _busyUsers.remove(uid));
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> user) async {
    final uid = _text(user['uid']);
    if (!canDeleteManagedAccount(
      uid: uid,
      currentUid: FirebaseAuth.instance.currentUser?.uid,
      busy: _busyUsers.contains(uid),
      profileStoreReady: _profileStoreReady == true,
    )) {
      return;
    }
    final isAdministrator =
        user['role'] == 'admin' || user['customAdmin'] == true;
    final accountIdentity = '${_displayName(user)} (${_text(user['email'])})';
    final confirmationMessage = isAdministrator
        ? 'Are you sure you want to delete this admin account? Their Firebase Authentication account will also be permanently deleted, along with their PESO profile and stored documents for $accountIdentity. This cannot be undone. If Firebase deletion cannot be verified, PESO access will be revoked and the pending deletion will remain visible for retry.'
        : 'This permanently removes the Firebase sign-in account, clears its PESO profile, and deletes stored documents for $accountIdentity. If Firebase deletion cannot be verified, PESO access is revoked and the pending deletion stays visible here for retry. This action cannot be undone.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: PesoToneColors.of(dialogContext, PesoTone.danger).foreground,
          size: 32,
        ),
        title: Text(
          isAdministrator
              ? 'Delete this administrator account?'
              : 'Remove this PESO account?',
        ),
        content: Text(confirmationMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: PesoToneColors.of(
                dialogContext,
                PesoTone.danger,
              ).foreground,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.delete_outline),
            label: Text(
              isAdministrator
                  ? 'Delete admin and Firebase account'
                  : 'Delete Firebase account',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busyUsers.add(uid);
      _error = null;
    });
    try {
      final response = await PesoApiClient.adminDeleteUser(uid);
      if (!mounted) return;
      // A partial cleanup is not a successful permanent deletion. Reload
      // canonical state so pending records remain visible for authorized retry.
      if (response['firebaseAuthAccountDeleted'] == true &&
          response['cleanupComplete'] == true) {
        setState(() => _users.removeWhere((item) => _text(item['uid']) == uid));
      } else {
        await _loadUsers(reset: true);
      }
      if (!mounted) return;
      _toast(
        response['firebaseAuthAccountDeleted'] == true &&
                response['cleanupComplete'] == true
            ? 'Firebase sign-in account deleted and PESO data cleanup completed.'
            : 'Firebase account deleted, but some document cleanup needs review.',
        error:
            response['firebaseAuthAccountDeleted'] != true ||
            response['cleanupComplete'] != true,
      );
    } on PesoApiException catch (error) {
      if (mounted &&
          (error.code == 'firebase_auth_delete_failed' ||
              error.code == 'account_cleanup_pending')) {
        await _loadUsers(reset: true);
      }
      if (mounted) _toast(_friendlyError(error), error: true);
    } catch (error) {
      if (mounted) {
        _toast(
          'Could not delete this account. Check the PESO API and retry.',
          error: true,
        );
      }
      debugPrint('[ADMIN_USERS] API delete failed: $error');
    } finally {
      if (mounted) setState(() => _busyUsers.remove(uid));
    }
  }

  void _toast(String message, {bool error = false}) {
    error
        ? AppToast.error(context, message)
        : AppToast.success(context, message);
  }

  // Helper to get application data for a user
  Map<String, dynamic> _getApplicationData(Map<String, dynamic> user) {
    final uid = _text(user['uid']);
    return _userApplicationMap[uid] ??
        {
          'barangay': _text(user['barangay']).isNotEmpty
              ? _text(user['barangay'])
              : _text(user['location']),
          'targetJob': _targetJob(user),
          'registeredDate': _text(user['createdAt']),
          'yearsExperience': _text(user['yearsExperience']),
          'matchStatus': _matchStatusOf(user),
        };
  }

  // Status badge widget (display only: colour + icon per match status).
  Widget _matchStatusCell(Map<String, dynamic> user) {
    final status = _matchStatusOf(user);
    final count = (user['matchedJobsCount'] as num?)?.toInt() ?? 0;
    final best = (user['bestMatchScore'] as num?)?.round();
    final jobs = (user['matchedJobs'] is List ? user['matchedJobs'] as List : const [])
        .whereType<Map>()
        .toList();
    final label = switch (status) {
      'matched' => 'Matched · $count job${count == 1 ? '' : 's'}',
      'low_qualification' => 'Low qualification',
      _ => 'Pending check',
    };
    final details = switch (status) {
      'matched' => [
        "Jobs in the applicant's Match list:",
        for (final job in jobs)
          '• ${_text(job['title'])} — ${(job['score'] as num?)?.round() ?? '?'}%'
              '${job['reasons'] is List && (job['reasons'] as List).isNotEmpty ? ' (${(job['reasons'] as List).join(', ')})' : ''}',
      ].join('\n'),
      'low_qualification' =>
        'No job matches the preferred occupation or checked skills, and none reached 50%.${best == null ? '' : ' Best: ${_text(user['bestMatchTitle'])} — $best%.'}'
            ' The applicant can answer the MRQ appeal or follow the AI action plan.',
      _ => 'Not checked yet, or the NSRP Form / resume changed and the jobs '
          'have not been checked again.',
    };
    return Tooltip(
      message: details,
      child: PesoStatusBadge(
        key: ValueKey<String>('admin-match-status-${_text(user['uid'])}'),
        label: label,
        tone: switch (status) {
          'matched' => PesoTone.success,
          'low_qualification' => PesoTone.danger,
          _ => PesoTone.warning,
        },
      ),
    );
  }

  /// Values each row needs; computed exactly as before, shared by the
  /// desktop table and the phone cards.
  _UserRowState _rowState(Map<String, dynamic> user) {
    final uid = _text(user['uid']);
    final role = _text(user['role']).ifEmpty('job_seeker');
    return _UserRowState(
      uid: uid,
      appData: _getApplicationData(user),
      busy: _busyUsers.contains(uid),
      protected: _protected(user),
      deleteProtected:
          uid.isEmpty || uid == FirebaseAuth.instance.currentUser?.uid,
      profileStoreReady: _profileStoreReady == true,
      profileMissing: user['profileMissing'] == true,
      deletionPending:
          user['deletionPending'] == true || user['deleted'] == true,
      isAdministrator: role == 'admin' || user['customAdmin'] == true,
    );
  }

  Widget _roleBadge(_UserRowState s) => PesoStatusBadge(
    label: s.isAdministrator ? 'Administrator' : 'Job seeker',
    tone: s.isAdministrator ? PesoTone.info : PesoTone.neutral,
    icon: s.isAdministrator
        ? Icons.admin_panel_settings_outlined
        : Icons.person_outline_rounded,
  );

  /// Active (used the app in the last 30 days) or Inactive, with the date.
  /// The job the applicant aims for: the NSRP preferred occupation first,
  /// then the profile title.
  String _targetJob(Map<String, dynamic> user, {Map<String, dynamic>? fallback}) {
    for (final value in [
      user['targetJob'],
      fallback?['professionalTitle'],
      fallback?['jobTitle'],
      user['professionalTitle'],
    ]) {
      final text = _text(value);
      if (text.isNotEmpty) return text;
    }
    return '—';
  }

  List<Map<String, dynamic>> _appliedJobs(Map<String, dynamic> user) =>
      (user['appliedJobs'] is List ? user['appliedJobs'] as List : const [])
          .whereType<Map>()
          .map((job) => Map<String, dynamic>.from(job))
          .toList();

  /// Jobs this user applied for: the newest title, how many more, and the
  /// full list (with status and match %) on hover or long-press.
  Widget _appliedJobsCell(Map<String, dynamic> user) {
    final jobs = _appliedJobs(user);
    final total = (user['appliedJobsCount'] as num?)?.toInt() ?? jobs.length;
    if (jobs.isEmpty) {
      return Text('No applications yet', style: PesoType.caption(context));
    }
    String line(Map<String, dynamic> job) {
      final score = job['matchScore'] is num
          ? ' · ${(job['matchScore'] as num).round()}%'
          : '';
      final employer = _text(job['employer']);
      return '${_text(job['jobTitle']).ifEmpty('Job')}'
          '${employer.isEmpty ? '' : ' — $employer'}'
          ' (${_text(job['status']).ifEmpty('submitted')}$score)';
    }
    return Tooltip(
      message: [
        for (final job in jobs) line(job),
        if (total > jobs.length) '…and ${total - jobs.length} more',
      ].join('\n'),
      child: Column(
        key: ValueKey<String>('admin-applied-jobs-${_text(user['uid'])}'),
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _text(jobs.first['jobTitle']).ifEmpty('Job'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PesoType.body(context).copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.pesoTextPrimary,
            ),
          ),
          Text(
            total > 1
                ? '+${total - 1} more · $total applications'
                : '1 application',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PesoType.caption(context).copyWith(fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _activityCell(Map<String, dynamic> user) {
    final activity = accountActivity(user);
    final last = accountLastActive(user);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        PesoStatusBadge(
          label: accountActivityLabel(activity),
          tone: switch (activity) {
            AccountActivity.activeToday ||
            AccountActivity.active => PesoTone.success,
            AccountActivity.inactive => PesoTone.warning,
            AccountActivity.neverSignedIn => PesoTone.neutral,
          },
          icon: activity == AccountActivity.inactive ||
                  activity == AccountActivity.neverSignedIn
              ? Icons.bedtime_outlined
              : Icons.circle,
        ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Last used ${_displayDate(last.toLocal().toIso8601String())}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PesoType.caption(context).copyWith(fontSize: 11.5),
            ),
          ),
      ],
    );
  }

  /// PESO access: Disabled / Deletion pending, otherwise Online or Offline
  /// (Online = the app was open in the last 5 minutes).
  Widget _accessBadge(Map<String, dynamic> user, _UserRowState s) {
    final disabled = user['disabled'] == true;
    if (s.deletionPending || disabled) {
      return PesoStatusBadge(
        label: s.deletionPending ? 'Deletion pending' : 'Disabled',
        tone: PesoTone.warning,
      );
    }
    final online = user['online'] == true;
    final lastSeen = DateTime.tryParse(_text(user['lastSeenAt']));
    final lastSeenLabel = lastSeen == null
        ? ''
        : '${_displayDate(lastSeen.toLocal().toIso8601String())} '
              '${lastSeen.toLocal().hour.toString().padLeft(2, '0')}:'
              '${lastSeen.toLocal().minute.toString().padLeft(2, '0')}';
    return Tooltip(
      message: lastSeenLabel.isEmpty
          ? 'No recent activity recorded.'
          : 'Last activity: $lastSeenLabel',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PesoStatusBadge(
            key: ValueKey('admin-presence-${s.uid}'),
            label: online ? 'Online' : 'Offline',
            tone: online ? PesoTone.success : PesoTone.neutral,
            icon: online ? Icons.circle : Icons.circle_outlined,
          ),
          if (lastSeenLabel.isNotEmpty)
            Text(
              'Seen $lastSeenLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PesoType.caption(context).copyWith(fontSize: 10.5),
            ),
        ],
      ),
    );
  }

  List<Widget> _documentButtons(Map<String, dynamic> user, _UserRowState s) {
    final info = PesoToneColors.of(context, PesoTone.info).foreground;
    return [
      IconButton(
        tooltip: 'View resume',
        icon: Icon(Icons.description_outlined, color: info, size: 22),
        onPressed: !s.profileStoreReady || _text(user['uid']).isEmpty
            ? null
            : () => AdminApplicantDocumentViewer.open(
                context,
                uid: s.uid,
                applicantName: _displayName(user),
                kind: 'resume',
              ),
      ),
      IconButton(
        tooltip: 'View NSRP Form 1',
        icon: Icon(Icons.assignment_outlined, color: info, size: 22),
        onPressed: !s.profileStoreReady || s.uid.isEmpty
            ? null
            : () => AdminApplicantDocumentViewer.open(
                context,
                uid: s.uid,
                applicantName: _displayName(user),
                kind: 'nsrp',
              ),
      ),
      IconButton(
        key: ValueKey('admin-delete-documents-${s.uid}'),
        tooltip: 'Delete resume / NSRP',
        icon: Icon(
          Icons.delete_outline_rounded,
          color: PesoToneColors.of(context, PesoTone.danger).foreground,
          size: 22,
        ),
        onPressed: !s.profileStoreReady || s.uid.isEmpty || s.busy
            ? null
            : () => unawaited(_deleteDocuments(user, s)),
      ),
    ];
  }

  /// Delete an applicant's resume and/or NSRP Form 1 (shared dialog).
  Future<void> _deleteDocuments(Map<String, dynamic> user, _UserRowState s) async {
    setState(() => _busyUsers.add(s.uid));
    try {
      final deleted = await confirmAndDeleteApplicantDocuments(
        context,
        uid: s.uid,
        name: _displayName(user),
      );
      if (deleted && mounted) await _loadUsers(reset: true);
    } finally {
      if (mounted) setState(() => _busyUsers.remove(s.uid));
    }
  }

  List<Widget> _actionButtons(Map<String, dynamic> user, _UserRowState s) {
    final info = PesoToneColors.of(context, PesoTone.info).foreground;
    final warning = PesoToneColors.of(context, PesoTone.warning).foreground;
    final danger = PesoToneColors.of(context, PesoTone.danger).foreground;
    return [
      IconButton(
        tooltip: 'View applicant record',
        onPressed: s.uid.isEmpty ? null : () => _viewUser(user),
        icon: Icon(Icons.visibility_outlined, size: 20, color: info),
      ),
      IconButton(
        tooltip: s.isAdministrator
            ? 'Already an administrator'
            : 'Grant administrator access',
        onPressed:
            s.busy ||
                s.protected ||
                s.profileMissing ||
                s.deletionPending ||
                !s.profileStoreReady ||
                user['disabled'] == true
            ? null
            : () => _promoteUser(user),
        icon: Icon(Icons.admin_panel_settings_outlined, size: 20, color: info),
      ),
      IconButton(
        tooltip: s.protected
            ? 'Protected administrator profile'
            : s.deletionPending
            ? 'Deletion is pending; retry cleanup instead of editing'
            : s.profileMissing
            ? 'No MongoDB profile is available to edit'
            : !s.profileStoreReady
            ? 'MongoDB profile data is unavailable'
            : 'Edit profile',
        onPressed:
            s.busy ||
                s.protected ||
                s.profileMissing ||
                s.deletionPending ||
                !s.profileStoreReady
            ? null
            : () => _editUser(user),
        icon: Icon(Icons.edit_outlined, size: 20, color: info),
      ),
      IconButton(
        tooltip: s.protected
            ? 'Protected administrator PESO access'
            : s.deletionPending
            ? 'Deletion is pending; retry cleanup instead'
            : s.profileMissing
            ? 'No MongoDB profile exists; delete the Firebase-only account instead'
            : (user['disabled'] == true
                  ? 'Restore PESO access'
                  : 'Disable PESO access'),
        onPressed:
            s.busy ||
                s.protected ||
                s.profileMissing ||
                s.deletionPending ||
                !s.profileStoreReady
            ? null
            : () => _toggleDisabled(user),
        icon: Icon(Icons.lock_outline, size: 20, color: warning),
      ),
      IconButton(
        tooltip: s.deleteProtected
            ? 'Open My Profile to delete your own account'
            : s.deletionPending
            ? 'Retry pending Firebase/document cleanup'
            : !s.profileStoreReady
            ? 'Reconnect MongoDB before deleting the account'
            : s.isAdministrator
            ? 'Delete administrator and Firebase account'
            : s.profileMissing
            ? 'Delete the Firebase-only account'
            : 'Delete Firebase account and PESO data',
        onPressed: canDeleteManagedAccount(
          uid: s.uid,
          currentUid: FirebaseAuth.instance.currentUser?.uid,
          busy: s.busy,
          profileStoreReady: s.profileStoreReady,
        )
            ? () => _deleteUser(user)
            : null,
        icon: Icon(Icons.delete_outline, size: 20, color: danger),
      ),
      if (s.busy)
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
    ];
  }

  Widget _userCard(Map<String, dynamic> user) {
    final s = _rowState(user);
    final appData = s.appData;
    final registered = _text(appData['registeredDate']);
    final years = _text(appData['yearsExperience']);
    Widget fact(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.pesoTextMuted),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: Text(label, style: PesoType.caption(context)),
          ),
          Expanded(
            child: Text(
              value,
              style: PesoType.label(context)
                  .copyWith(color: context.pesoTextPrimary, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
    return PesoCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _displayName(user),
                  style: PesoType.label(context)
                      .copyWith(color: context.pesoTextPrimary, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  _text(user['email']).ifEmpty('No email'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PesoType.caption(context).copyWith(fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _matchStatusCell(user),
                    _roleBadge(s),
                    _accessBadge(user, s),
                  ],
                ),
                fact(
                  Icons.location_on_outlined,
                  'Barangay',
                  _text(appData['barangay']).ifEmpty('—'),
                ),
                fact(
                  Icons.work_outline_rounded,
                  'Target job',
                  _text(appData['targetJob']).ifEmpty('—'),
                ),
                fact(
                  Icons.phone_outlined,
                  'Phone',
                  _text(user['phoneNumber']).ifEmpty('—'),
                ),
                fact(
                  Icons.event_outlined,
                  'Registered',
                  registered.isNotEmpty ? _displayDate(registered) : '—',
                ),
                fact(
                  Icons.timeline_outlined,
                  'Work exp (yrs)',
                  years.isNotEmpty ? years : '0',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('Applied jobs', style: PesoType.label(context).copyWith(fontSize: 12)),
          const SizedBox(height: 2),
          _appliedJobsCell(user),
          const SizedBox(height: 8),
          _activityCell(user),
          const SizedBox(height: 8),
          Divider(height: 1, color: context.pesoBorder),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ..._documentButtons(user, s),
              ..._actionButtons(user, s),
            ],
          ),
        ],
      ),
    );
  }

  DataColumn _column(String label, double width) => DataColumn(
    label: SizedBox(
      width: width,
      child: Text(label, style: PesoType.label(context).copyWith(fontSize: 13)),
    ),
  );

  Widget _userTable(List<Map<String, dynamic>> filtered) {
    final cellStyle = PesoType.body(context)
        .copyWith(fontSize: 13, color: context.pesoTextPrimary);
    final mutedStyle = PesoType.caption(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.pesoSurface,
        border: Border.all(color: context.pesoBorder),
        borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStatePropertyAll(context.pesoRaisedSurface),
            dataRowMinHeight: 56,
            dataRowMaxHeight: 64,
            columns: [
              _column('Registered user', 180),
              _column('Email', 180),
              _column('Phone', 120),
              _column('Barangay', 130),
              _column('Target job', 150),
              _column('Applied jobs', 190),
              _column('Registered date', 130),
              _column('Work exp (yrs)', 120),
              _column('Match status', 160),
              _column('Resume / NSRP', 160),
              _column('Activity', 150),
              _column('Role', 140),
              _column('PESO access', 140),
              _column('Actions', 260),
            ],
            rows: filtered.map((user) {
              final s = _rowState(user);
              final appData = s.appData;
              return DataRow(
                cells: [
                  DataCell(
                    SizedBox(
                      width: 180,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayName(user),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: cellStyle.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            s.uid,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mutedStyle.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 180,
                      child: Text(
                        _text(user['email']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cellStyle,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      _text(user['phoneNumber']).ifEmpty('—'),
                      style: cellStyle,
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 130,
                      child: Text(
                        appData['barangay'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cellStyle,
                      ),
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 150,
                      child: Text(
                        appData['targetJob'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cellStyle,
                      ),
                    ),
                  ),
                  DataCell(SizedBox(width: 190, child: _appliedJobsCell(user))),
                  DataCell(
                    SizedBox(
                      width: 130,
                      child: appData['registeredDate'].isNotEmpty
                          ? Text(
                              _displayDate(appData['registeredDate']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: cellStyle,
                            )
                          : Text('—', style: mutedStyle),
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 120,
                      child: appData['yearsExperience'].isNotEmpty
                          ? Text(
                              _text(appData['yearsExperience']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: cellStyle,
                            )
                          : Text('0', style: mutedStyle),
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 160,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _matchStatusCell(user),
                      ),
                    ),
                  ),
                  // Viewing is read-only; mutation protection does not
                  // prevent authorized admins from inspecting a resume.
                  DataCell(
                    SizedBox(
                      width: 160,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: _documentButtons(user, s),
                      ),
                    ),
                  ),
                  DataCell(SizedBox(width: 150, child: _activityCell(user))),
                  DataCell(_roleBadge(s)),
                  DataCell(_accessBadge(user, s)),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: _actionButtons(user, s),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final compact = viewportWidth < 720;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Job Applicants',
                style: PesoType.pageTitle(context, compact: compact),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage and review all job applicants',
                style: PesoType.body(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: viewportWidth < 420
                  ? (viewportWidth - 64).clamp(220.0, 320.0).toDouble()
                  : 320.0,
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: pesoInputDecoration(
                  context,
                  label: 'Search registered users',
                  hintText: 'Name, email, or account ID',
                  icon: Icons.search,
                ),
              ),
            ),
            PesoButton(
              label: 'Refresh',
              icon: Icons.refresh,
              variant: PesoButtonVariant.secondary,
              onPressed: _loading ? null : () => _loadUsers(reset: true),
            ),
            PesoButton(
              label: 'Add administrator',
              icon: Icons.admin_panel_settings_outlined,
              variant: PesoButtonVariant.secondary,
              onPressed: _loading || _profileStoreReady != true
                  ? null
                  : _showAdminAdder,
            ),
            PesoStatusChip(
              label: '${_users.length} account(s) loaded',
              tone: PesoTone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _matchFilterChips(),
        const SizedBox(height: 16),
        // Warning boxes (existing logic preserved)
        if (_firebaseAuthSyncAvailable == false)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: PesoNotice(
              tone: PesoTone.warning,
              message: 'Firebase Auth synchronization is unavailable. This list currently shows MongoDB profiles only; accounts that still exist in Firebase but have no MongoDB profile cannot be listed or deleted until Firebase Admin credentials are configured on the API.',
            ),
          ),
        if (_profileStoreReady == false)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: PesoNotice(
              tone: PesoTone.warning,
              message: 'MongoDB is not connected. PESO profiles, profile edits, access-status changes, and deletion cleanup are unavailable until the Atlas connection is restored.',
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PesoCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: PesoToneColors.of(
                      context,
                      PesoTone.danger,
                    ).foreground,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_error!, style: PesoType.body(context))),
                  PesoButton(
                    label: 'Retry',
                    variant: PesoButtonVariant.text,
                    onPressed: () => _loadUsers(reset: true),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: _loading && _users.isEmpty
              ? ListView(
                  children: const [
                    PesoSkeleton(height: 64, radius: PesoTokens.radiusMD),
                    SizedBox(height: 8),
                    PesoSkeleton(height: 64, radius: PesoTokens.radiusMD),
                    SizedBox(height: 8),
                    PesoSkeleton(height: 64, radius: PesoTokens.radiusMD),
                  ],
                )
              : _users.isEmpty && _error == null
              ? const SingleChildScrollView(
                  child: PesoEmptyState(
                    icon: Icons.group_off_outlined,
                    title: 'No accounts found',
                    message: 'No accounts were returned from the available Firebase/MongoDB account source. Check any sync warning above if you expected registered users.',
                  ),
                )
              // A load error is already explained above; do not also
              // claim that the search found nothing.
              : _users.isEmpty
              ? const SizedBox.shrink()
              : filtered.isEmpty
              ? const SingleChildScrollView(
                  child: PesoEmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No matches',
                    message: 'No accounts match that search.',
                  ),
                )
              : compact
              ? ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _userCard(filtered[index]),
                )
              : _userTable(filtered),
        ),
        if (_nextPageToken != null)
          Align(
            alignment: Alignment.center,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PesoButton(
                label: _loadingMore ? 'Loading more...' : 'Load more profiles',
                icon: Icons.expand_more,
                variant: PesoButtonVariant.secondary,
                loading: _loadingMore,
                onPressed: _loadingMore ? null : () => _loadUsers(reset: false),
              ),
            ),
          ),
      ],
    );
  }
}

class _UserRowState {
  const _UserRowState({
    required this.uid,
    required this.appData,
    required this.busy,
    required this.protected,
    required this.deleteProtected,
    required this.profileStoreReady,
    required this.profileMissing,
    required this.deletionPending,
    required this.isAdministrator,
  });

  final String uid;
  final Map<String, dynamic> appData;
  final bool busy;
  final bool protected;
  final bool deleteProtected;
  final bool profileStoreReady;
  final bool profileMissing;
  final bool deletionPending;
  final bool isAdministrator;
}

// Helper extension on String
extension on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}

// Capitalize first letter of a string
String capitalize(String s) =>
    s.isNotEmpty ? s[0].toUpperCase() + s.substring(1).toLowerCase() : s;
