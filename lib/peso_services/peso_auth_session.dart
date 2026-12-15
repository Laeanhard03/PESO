import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Firebase-only bearer/session provider for authenticated PESO API calls.
/// Email/password and Google are the only enabled app authentication flows.
class PesoAuthSession {
  PesoAuthSession._();

  static const FlutterSecureStorage _legacyStorage = FlutterSecureStorage();
  static bool _legacyCleanupAttempted = false;

  // Per-account session issued by the PESO API. It is deliberately kept
  // separate from the Firebase bearer token: Firebase proves identity, this
  // token proves which single device owns the account's active session.
  static const FlutterSecureStorage _sessionStorage = FlutterSecureStorage();
  static const String _sessionTokenKey = 'peso.session.token';
  static const String _sessionUidKey = 'peso.session.uid';
  static String? _cachedSessionToken;
  static String? _cachedSessionUid;
  static bool _sessionCacheLoaded = false;

  static Future<void> _clearLegacySmsSessionData() async {
    if (_legacyCleanupAttempted) return;
    _legacyCleanupAttempted = true;

    // Remove tokens from the retired SMS-only sign-in feature. They are no
    // longer accepted by the backend and must never become an auth fallback.
    try {
      await _legacyStorage.write(key: 'peso.sms.active', value: '0');
      await _legacyStorage.delete(key: 'peso.sms.session_token');
      await _legacyStorage.delete(key: 'peso.sms.expires_at');
      await _legacyStorage.delete(key: 'peso.sms.user');
    } catch (_) {
      // A cleanup issue must not replace or weaken the current Firebase identity.
    }
  }

  static Future<String?> getBearerToken() async {
    await _clearLegacySmsSessionData();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) return null;
    return token;
  }

  static Future<bool> hasAuthenticatedSession() async =>
      (await getBearerToken()) != null;

  static Future<String?> currentUid() async {
    await _clearLegacySmsSessionData();
    return FirebaseAuth.instance.currentUser?.uid;
  }

  static Future<void> _loadSessionOnce() async {
    if (_sessionCacheLoaded) return;
    _sessionCacheLoaded = true;
    try {
      final token = await _sessionStorage.read(key: _sessionTokenKey);
      final uid = await _sessionStorage.read(key: _sessionUidKey);
      _cachedSessionToken = (token == null || token.isEmpty) ? null : token;
      _cachedSessionUid = (uid == null || uid.isEmpty) ? null : uid;
    } catch (_) {
      _cachedSessionToken = null;
      _cachedSessionUid = null;
    }
    // Web fallback: secure storage can be unavailable across reloads; keep the
    // device session token in SharedPreferences so refresh stays signed in.
    if (_cachedSessionToken == null || _cachedSessionUid == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final token = prefs.getString(_sessionTokenKey);
        final uid = prefs.getString(_sessionUidKey);
        _cachedSessionToken ??= (token == null || token.isEmpty) ? null : token;
        _cachedSessionUid ??= (uid == null || uid.isEmpty) ? null : uid;
      } catch (_) {}
    }
  }

  /// The single-device session token for the signed-in account, if one has
  /// been claimed. Null means the client must claim one before assuming it is
  /// the active device.
  static Future<String?> getSessionToken() async {
    await _loadSessionOnce();
    return _cachedSessionToken;
  }

  /// The Firebase UID this stored session token belongs to. It lets callers
  /// avoid reusing a previous account's token after a different sign-in.
  static Future<String?> getSessionUid() async {
    await _loadSessionOnce();
    return _cachedSessionUid;
  }

  /// The stored session token, but only when it belongs to the account that
  /// is signed in right now. After switching accounts in the same browser the
  /// old account's token must not be sent, or the API rejects every request.
  static Future<String?> sessionTokenForCurrentUser() async {
    await _loadSessionOnce();
    final token = _cachedSessionToken;
    if (token == null || token.isEmpty) return null;
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      uid = null;
    }
    return uid != null && uid == _cachedSessionUid ? token : null;
  }

  static Future<void> saveSession({
    required String token,
    required String uid,
  }) async {
    _cachedSessionToken = token;
    _cachedSessionUid = uid;
    _sessionCacheLoaded = true;
    try {
      await _sessionStorage.write(key: _sessionTokenKey, value: token);
      await _sessionStorage.write(key: _sessionUidKey, value: uid);
    } catch (_) {
      // Persisting the session is best effort; the in-memory cache still lets
      // the current app run validate against the backend.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionTokenKey, token);
      await prefs.setString(_sessionUidKey, uid);
    } catch (_) {}
  }

  static Future<void> clearSession() async {
    _cachedSessionToken = null;
    _cachedSessionUid = null;
    _sessionCacheLoaded = true;
    try {
      await _sessionStorage.delete(key: _sessionTokenKey);
      await _sessionStorage.delete(key: _sessionUidKey);
    } catch (_) {
      // A storage failure must not block signing out.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionTokenKey);
      await prefs.remove(_sessionUidKey);
    } catch (_) {}
  }
}
