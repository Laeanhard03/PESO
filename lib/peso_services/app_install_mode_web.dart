import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// True when the site was opened from the Home Screen: Chrome/Android report
/// `display-mode: standalone`; iOS Safari sets `navigator.standalone`.
bool isStandaloneWebApp() {
  try {
    if (web.window.matchMedia('(display-mode: standalone)').matches) {
      return true;
    }
    final standalone = (web.window.navigator as JSObject).getProperty<JSAny?>(
      'standalone'.toJS,
    );
    return standalone.dartify() == true;
  } catch (_) {
    return false;
  }
}
