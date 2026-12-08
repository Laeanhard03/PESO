import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_services/presence_heartbeat.dart';

void main() {
  testWidgets('beats now and every interval, pauses in background, stops', (tester) async {
    var beats = 0;
    final heartbeat = PresenceHeartbeat(
      beat: () async => beats++,
      every: const Duration(minutes: 2),
    );
    heartbeat.start();
    heartbeat.start(); // a second start does nothing
    await tester.pump();
    expect(beats, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(beats, 2);
    heartbeat.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 6));
    expect(beats, 2, reason: 'no beats while in the background');
    heartbeat.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(beats, 3);
    heartbeat.stop();
    await tester.pump(const Duration(minutes: 6));
    expect(beats, 3);
    expect(heartbeat.isRunning, isFalse);
  });

  testWidgets('a failing beat is ignored', (tester) async {
    final heartbeat = PresenceHeartbeat(beat: () async => throw Exception('offline'));
    heartbeat.start();
    await tester.pump();
    expect(tester.takeException(), isNull);
    heartbeat.stop();
  });
}
