/// Whether an account is still being used, for the Admin user list.
///
/// Based on the last time the app was used (Firebase session refresh) or,
/// failing that, the last sign-in. This is separate from "Disabled", which
/// only means PESO access was turned off by an admin.
library;

/// Accounts used within this many days count as active.
const int activeAccountDays = 30;

enum AccountActivity { activeToday, active, inactive, neverSignedIn }

DateTime? _parse(Object? value) {
  final text = (value ?? '').toString().trim();
  if (text.isEmpty) return null;
  // Firebase metadata uses RFC 1123 ("Tue, 08 Dec 2026 01:02:03 GMT").
  return DateTime.tryParse(text) ?? _parseHttpDate(text);
}

const _months = <String, int>{
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

DateTime? _parseHttpDate(String text) {
  final match = RegExp(
    r'(\d{1,2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(text);
  if (match == null) return null;
  final month = _months[match.group(2)!.toLowerCase()];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
}

/// The last time this account used the app, or null if never.
DateTime? accountLastActive(Map<String, dynamic> user) =>
    _parse(user['lastActiveAt']) ?? _parse(user['lastSignInAt']);

AccountActivity accountActivity(Map<String, dynamic> user, {DateTime? now}) {
  final last = accountLastActive(user);
  if (last == null) return AccountActivity.neverSignedIn;
  final age = (now ?? DateTime.now()).toUtc().difference(last.toUtc());
  if (age.inHours < 24) return AccountActivity.activeToday;
  if (age.inDays < activeAccountDays) return AccountActivity.active;
  return AccountActivity.inactive;
}

String accountActivityLabel(AccountActivity activity) => switch (activity) {
  AccountActivity.activeToday => 'Active today',
  AccountActivity.active => 'Active',
  AccountActivity.inactive => 'Inactive',
  AccountActivity.neverSignedIn => 'Never signed in',
};
