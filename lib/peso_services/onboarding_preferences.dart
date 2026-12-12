import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers on this device that the app introduction was finished or
/// skipped, so it is shown once. It stores only a yes/no flag, no personal
/// data, so it uses plain app preferences: the encrypted store took 1.3–2.3 s
/// to answer on an Android cold start, long enough to show the intro again.
abstract final class OnboardingPreferences {
  static const String _key = 'jobkonek.app-intro.v1';
  static const Duration _timeout = Duration(seconds: 3);

  /// Keeps the answer for this session if device storage is unavailable.
  static bool? _sessionSeen;

  @visibleForTesting
  static void debugReset({bool? seen}) => _sessionSeen = seen;

  static Future<bool> hasSeen() async {
    final known = _sessionSeen;
    if (known != null) return known;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(_timeout);
      return _sessionSeen = prefs.getBool(_key) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen() async {
    _sessionSeen = true;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(_timeout);
      await prefs.setBool(_key, true);
    } catch (_) {
      // The session flag still stops a repeat until the app restarts.
    }
  }
}
