import 'package:flutter/material.dart';

/// UI policy only. Protected API routes independently enforce authorization.
bool isProtectedAdminAccountMutation(
  Map<String, dynamic> user, {
  required String? currentUid,
}) {
  final uid = user['uid']?.toString() ?? '';
  return user['role'] == 'admin' ||
      user['customAdmin'] == true ||
      uid == currentUid;
}

/// Account deletion remains unavailable for self, missing IDs, busy rows,
/// or an unavailable profile store.
bool canDeleteManagedAccount({
  required String uid,
  required String? currentUid,
  required bool busy,
  required bool profileStoreReady,
}) =>
    uid.isNotEmpty && uid != currentUid && !busy && profileStoreReady;

class StatusStyle {
  final String label;
  final Color text;
  final Color bg;
  final Color dot;

  const StatusStyle(this.label, this.text, this.bg, this.dot);
}

// Job-matching status (replaces the old AI-exam / assessment status).
const Map<String, StatusStyle> kMatchStyles = {
  'matched': StatusStyle(
    'Matched to a Job',
    Color(0xFF047857),
    Color(0xFFECFDF5),
    Color(0xFF10B981),
  ),
  'not_matched': StatusStyle(
    'Users with Low Qualification',
    Color(0xFFBE123C),
    Color(0xFFFFF1F2),
    Color(0xFFF43F5E),
  ),
  'pending': StatusStyle(
    'Resume Under Review',
    Color(0xFFB45309),
    Color(0xFFFFFBEB),
    Color(0xFFF59E0B),
  ),
};

class Applicant {
  final String uid;
  final int id;
  final String name;
  final String barangay;
  final String targetJob;
  final DateTime registeredDate;
  final int yearsExperience;
  final bool resumeSubmitted;
  final bool formSubmitted;
  final String matchStatus; // pending | matched | not_matched
  final int matchedJobsCount;
  final String resumeFileName;

  Applicant({
    required this.uid,
    required this.id,
    required this.name,
    required this.barangay,
    required this.targetJob,
    required this.registeredDate,
    required this.yearsExperience,
    required this.resumeSubmitted,
    required this.formSubmitted,
    required this.matchStatus,
    required this.matchedJobsCount,
    required this.resumeFileName,
  });
}

/// A job seeker's concern (sent from Settings → Help & Concerns).
class Concern {
  final String id;
  final String applicantName;
  final String barangay;
  final String targetJob;
  final String message;
  final DateTime submittedDate;
  final String topicLabel;
  final String email;
  bool resolved;
  String reply;
  DateTime? repliedAt;

  Concern({
    required this.id,
    required this.applicantName,
    required this.barangay,
    required this.targetJob,
    required this.message,
    required this.submittedDate,
    this.topicLabel = '',
    this.email = '',
    this.resolved = false,
    this.reply = '',
    this.repliedAt,
  });

  factory Concern.fromJson(Map<String, dynamic> json) => Concern(
    id: json['id']?.toString() ?? '',
    applicantName: json['applicantName']?.toString() ?? 'Job seeker',
    barangay: json['barangay']?.toString() ?? '',
    targetJob: json['jobTitle']?.toString() ?? '',
    message: json['message']?.toString() ?? '',
    submittedDate:
        DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal() ??
        DateTime.now(),
    topicLabel: json['topicLabel']?.toString() ?? '',
    email: json['email']?.toString() ?? '',
    resolved: json['status'] == 'resolved',
    reply: json['reply']?.toString() ?? '',
    repliedAt: DateTime.tryParse(json['repliedAt']?.toString() ?? '')?.toLocal(),
  );
}

enum AdminTab {
  analytics,
  users,
  concerns,
  developmentNotes,
  jobs,
  facebookImporter,
  applications,
  ingestion,
  export,
  geminiKeys,
  platform,
  siteContent,
  settings,
  profile,
}

/// Sidebar groups, in display order.
enum AdminNavGroup { overview, jobs, applicants, system }

const Map<AdminNavGroup, String> kNavGroupLabels = {
  AdminNavGroup.overview: 'Overview',
  AdminNavGroup.jobs: 'Jobs',
  AdminNavGroup.applicants: 'Applicants',
  AdminNavGroup.system: 'System',
};

class NavItem {
  final AdminTab tab;
  final String label;
  final IconData icon;
  final String title;
  final String description;
  final AdminNavGroup group;

  const NavItem(
    this.tab,
    this.label,
    this.icon,
    this.title,
    this.description, {
    required this.group,
  });
}

/// One entry per page. Each page is reachable from exactly one place, and
/// its title and description are shown once, in the top bar.
const List<NavItem> kNavItems = [
  NavItem(
    AdminTab.analytics,
    'Dashboard',
    Icons.space_dashboard_outlined,
    'Dashboard',
    'Job seeker registrations and job matching across Montalban barangays.',
    group: AdminNavGroup.overview,
  ),
  NavItem(
    AdminTab.concerns,
    'Concerns & Feedback',
    Icons.forum_outlined,
    'Concerns & Feedback',
    'Messages from job seekers who were not matched, and other concerns they raised.',
    group: AdminNavGroup.overview,
  ),
  NavItem(
    AdminTab.jobs,
    'Job Postings',
    Icons.work_outline,
    'Job Postings',
    'Create and manage job postings, recruitment PDFs and the PESO desk details.',
    group: AdminNavGroup.jobs,
  ),
  NavItem(
    AdminTab.facebookImporter,
    'Facebook Job Importer',
    Icons.facebook_rounded,
    'Facebook Job Importer',
    'Turn public PESO Facebook hiring posts into drafts, review them, then publish.',
    group: AdminNavGroup.jobs,
  ),
  NavItem(
    AdminTab.users,
    'Job Seekers',
    Icons.manage_accounts_outlined,
    'Job Seekers',
    'Job seeker accounts, profiles and their NSRP and resume documents.',
    group: AdminNavGroup.applicants,
  ),
  NavItem(
    AdminTab.applications,
    'Recruitment Pipeline',
    Icons.assignment_outlined,
    'Recruitment Pipeline',
    'Job applications and DOLE SPRS export records.',
    group: AdminNavGroup.applicants,
  ),
  NavItem(
    AdminTab.geminiKeys,
    'AI Settings',
    Icons.auto_awesome_outlined,
    'AI Settings',
    'Gemini API keys and job matching preferences.',
    group: AdminNavGroup.system,
  ),
  NavItem(
    AdminTab.siteContent,
    'Landing Content',
    Icons.photo_library_outlined,
    'Landing Content',
    'Public gallery photos and employer-partner logos.',
    group: AdminNavGroup.system,
  ),
  NavItem(
    AdminTab.developmentNotes,
    'Development Notepad',
    Icons.sticky_note_2_outlined,
    'Development Notepad',
    'Record, review and update PESO project development notes and follow-up actions.',
    group: AdminNavGroup.system,
  ),
  NavItem(
    AdminTab.profile,
    'My Account',
    Icons.person_outline,
    'My Account',
    'Your administrator identity, session and account actions.',
    group: AdminNavGroup.system,
  ),
];

/// The sidebar entry for [tab]. Retired tabs map to the page that replaced them.
NavItem navItemFor(AdminTab tab) {
  final target = switch (tab) {
    AdminTab.settings => AdminTab.profile,
    AdminTab.ingestion => AdminTab.jobs,
    AdminTab.export => AdminTab.applications,
    AdminTab.platform => AdminTab.geminiKeys,
    _ => tab,
  };
  return kNavItems.firstWhere((item) => item.tab == target);
}
