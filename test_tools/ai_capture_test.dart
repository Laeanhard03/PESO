// TEMPORARY visual-QA helper: AI processing screen paused on the documents step.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_services/profile_artifact_service.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/ai_processing_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';

import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('ai_${mode.name}', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final key = GlobalKey();
      final services = AIProcessingServices(
        saveSources: ({resumeData, pesoFormData, onboardingText}) async {},
        saveDocuments: (_) => Completer<ProfileArtifactSaveResult>().future,
        extractProfile: ({
          required artifacts,
          rawText,
          persist = false,
          required localOnly,
        }) async => {},
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: PesoTheme.light,
            darkTheme: PesoTheme.dark,
            themeMode: mode,
            home: AIProcessingScreen(services: services),
          ),
        ),
      );
      await base.shot(tester, key, 'ai_${mode.name}');
    });
  }
}
