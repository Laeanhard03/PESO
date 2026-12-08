import 'dart:async';

import 'package:flutter/widgets.dart';

import 'peso_api_client.dart';

/// Tells the backend "this account is online" every 2 minutes while the app
/// is open and in front. Admin shows Online / Offline from this. Pauses when
/// the app goes to the background. Failures are ignored (best effort).
class PresenceHeartbeat with WidgetsBindingObserver {
  PresenceHeartbeat({
    Future<void> Function()? beat,
    this.every = const Duration(minutes: 2),
  }) : _beat = beat ?? (() => PesoApiClient.sendPresence());

  final Future<void> Function() _beat;
  final Duration every;
  Timer? _timer;
  bool _started = false;

  bool get isRunning => _timer != null;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  void stop() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }

  void _resume() {
    _timer?.cancel();
    unawaited(_safeBeat());
    _timer = Timer.periodic(every, (_) => unawaited(_safeBeat()));
  }

  Future<void> _safeBeat() async {
    try {
      await _beat();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_started) return;
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      _timer = null;
    }
  }
}
