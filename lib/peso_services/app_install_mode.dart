import 'package:flutter/foundation.dart';

import 'app_install_mode_stub.dart'
    if (dart.library.js_interop) 'app_install_mode_web.dart'
    as platform;

/// Whether JobKonek runs as an installed app: the Android/iOS build, or the
/// website opened from the Home Screen (standalone PWA). A normal browser tab
/// is not an installed app, so website visitors never get the app intro.
abstract final class AppInstallMode {
  /// Test hook; `null` uses the real platform check.
  @visibleForTesting
  static bool? debugOverride;

  static bool get isInstalledApp =>
      debugOverride ?? (!kIsWeb || platform.isStandaloneWebApp());
}
