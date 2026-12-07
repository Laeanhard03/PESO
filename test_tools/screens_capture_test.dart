// TEMPORARY visual-QA helper (not part of the app or test suite).
// Renders real screens with the bundled Inter font and saves PNGs.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Landingpage/landingpage_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/adaptive_nav_bar.dart';

const outDir = String.fromEnvironment('OUT', defaultValue: 'build/shots');

Future<void> loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']) {
    final bytes = File('lib/assets/fonts/Inter-$w.ttf').readAsBytesSync();
    inter.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await inter.load();
  final icons = FontLoader('MaterialIcons');
  final iconBytes = File(
    'C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  ).readAsBytesSync();
  icons.addFont(Future.value(ByteData.view(iconBytes.buffer)));
  await icons.load();
}

Future<void> shot(WidgetTester tester, GlobalKey key, String name) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.runAsync(() async {
    // Let asset images decode.
    for (final element in find.byType(Image).evaluate()) {
      final widget = element.widget as Image;
      await precacheImage(widget.image, element);
    }
  });
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 0.75);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(outDir).createSync(recursive: true);
    File('$outDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Widget _app(GlobalKey key, ThemeMode mode) => RepaintBoundary(
  key: key,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: PesoTheme.light,
    darkTheme: PesoTheme.dark,
    themeMode: mode,
    home: const LandingPage(),
  ),
);

void main() {
  setUpAll(loadFonts);

  final sizes = {
    'desktop': const Size(1440, 5200),
    'mobile': const Size(390, 9000),
  };
  final pages = <String, int>{'home': 0, 'jobs': 1, 'history': 3, 'about': 4};

  for (final size in sizes.entries) {
    for (final page in pages.entries) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        if (mode == ThemeMode.dark && size.key == 'mobile' && page.key != 'home') continue;
        final name = '${page.key}_${size.key}_${mode.name}';
        testWidgets(name, (tester) async {
          tester.view.physicalSize = size.value;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final key = GlobalKey();
          await tester.pumpWidget(_app(key, mode));
          await tester.pump(const Duration(milliseconds: 800));
          if (page.value != 0) {
            tester
                .widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar))
                .onTabSelected(page.value);
          }
          await shot(tester, key, name);
        });
      }
    }
  }
}
