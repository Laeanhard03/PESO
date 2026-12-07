// TEMPORARY: renders the download section so the QR can be decoded offline.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Landingpage/landingpage_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  for (final w in [390.0, 1280.0]) {
    testWidgets('qr_$w', (tester) async {
      tester.view.physicalSize = Size(w, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(theme: PesoTheme.light, home: const LandingPage()));
      await tester.pump(const Duration(seconds: 1));
      final qr = find.byKey(const Key('peso-download-qr-code'));
      await tester.ensureVisible(qr);
      await tester.pump(const Duration(seconds: 2));
      final section = find.byKey(const Key('peso-download-app'));
      await tester.ensureVisible(section);
      await tester.pump(const Duration(seconds: 2));
      // Capture just the QR at 2x so the decoder sees crisp modules.
      final ro = tester.renderObject(find.descendant(of: qr, matching: find.byType(CustomPaint)).first) as RenderBox;
      final layer = OffsetLayer();
      final img = await tester.runAsync(() async {
        RenderRepaintBoundary? rb;
        ro.visitChildren((_) {});
        rb = ro.parent is RenderRepaintBoundary ? ro.parent as RenderRepaintBoundary : null;
        return rb;
      });
      layer.dispose();
      img;
      final b = find.ancestor(of: qr, matching: find.byType(RepaintBoundary)).first;
      final boundary = tester.renderObject(b) as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('${const String.fromEnvironment('OUT')}/qr_$w.png').writeAsBytesSync(bytes!);
      // Also save the whole section for a visual check.
      final sb = find.ancestor(of: section, matching: find.byType(RepaintBoundary)).first;
      final sbytes = await tester.runAsync(() async {
        final image = await (tester.renderObject(sb) as RenderRepaintBoundary).toImage(pixelRatio: 0.75);
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      File('${const String.fromEnvironment('OUT')}/download_$w.png').writeAsBytesSync(sbytes!);
    });
  }
}
