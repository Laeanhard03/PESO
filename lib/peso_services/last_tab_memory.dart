import 'package:shared_preferences/shared_preferences.dart';

/// Remembers the last open tab of the user and admin workspaces on this
/// device, so a refresh or a new browser tab opens the same page instead of
/// jumping back to the first tab. Stores only a tab name, no personal data.
abstract final class LastTabMemory {
  static String _key(String area, String? uid) =>
      'jobkonek.last-tab.$area.${uid ?? 'anon'}';

  static Future<String?> read(String area, String? uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_key(area, uid));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String area, String? uid, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(area, uid), value);
    } catch (_) {
      // Best effort: the workspace still works without remembering the tab.
    }
  }
}
