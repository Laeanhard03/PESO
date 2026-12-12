import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_logic/account_activity.dart';

void main() {
  final now = DateTime.utc(2026, 12, 8, 12);

  test('recent use is active, 30+ days is inactive', () {
    expect(
      accountActivity({'lastActiveAt': 'Tue, 08 Dec 2026 09:00:00 GMT'}, now: now),
      AccountActivity.activeToday,
    );
    expect(
      accountActivity({'lastActiveAt': '2026-11-20T08:00:00Z'}, now: now),
      AccountActivity.active,
    );
    expect(
      accountActivity({'lastSignInAt': 'Mon, 02 Nov 2026 08:00:00 GMT'}, now: now),
      AccountActivity.inactive,
    );
    expect(accountActivity(const {}, now: now), AccountActivity.neverSignedIn);
  });

  test('last use prefers the session refresh over the sign-in', () {
    final last = accountLastActive({
      'lastActiveAt': 'Mon, 07 Dec 2026 10:00:00 GMT',
      'lastSignInAt': 'Sun, 01 Nov 2026 10:00:00 GMT',
    });
    expect(last, DateTime.utc(2026, 12, 7, 10));
  });
}
