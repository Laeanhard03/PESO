// TEMPORARY visual-QA helper. Sample values exist only in this render script.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';
import 'package:peso_prototype/peso_ui/User/user_ai_profile_tab.dart';
import 'screens_capture_test.dart' as base;

void main() {
  setUpAll(base.loadFonts);
  for (final size in {'mobile': const Size(390, 3400), 'desktop': const Size(1280, 2900)}.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final pending in [false, true]) {
        if (pending && (mode == ThemeMode.dark || size.key == 'desktop')) continue;
        final name = 'profile_${size.key}_${mode.name}${pending ? '_pending' : ''}';
        testWidgets(name, (tester) async {
          tester.view.physicalSize = size.value;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final key = GlobalKey();
          await tester.pumpWidget(RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: PesoTheme.light, darkTheme: PesoTheme.dark, themeMode: mode,
              home: Scaffold(
                body: UserAiProfileTab(
                  nameController: TextEditingController(text: 'Juan Dela Cruz'),
                  titleController: TextEditingController(text: 'Office Administrative Assistant'),
                  bioController: TextEditingController(text: 'Organized office staff with 3 years of experience in records and customer service.'),
                  userSkills: pending ? const [] : const ['MS Office', 'Data encoding', 'Customer service', 'Filing & records'],
                  aiProfileData: const {
                    'yearsExperience': 3,
                    'education': ['BS Office Administration'],
                    'employmentHistory': ['Office Clerk — Sample Trading (2021–2024)'],
                    'certifications': ['TESDA CSS NC II'],
                  },
                  aiExtractionUnavailable: pending,
                  onRetryAi: () async {},
                  resumeData: const {'fileName': 'resume.pdf', 'template': 'Classic', 'fields': [
                    {'section': 'Contact', 'label': 'City', 'value': 'Rodriguez, Rizal'},
                  ]},
                  pesoFormData: const {'documentType': 'nsrp', 'entries': [
                    {'label': 'Surname', 'value': 'Dela Cruz'},
                    {'label': 'Education', 'value': 'BS Office Administration'},
                  ]},
                  artifacts: pending ? const [] : const [
                    {'category': 'resume_upload', 'fileName': 'resume.pdf', 'sizeBytes': 182000},
                    {'category': 'nsrp_form', 'fileName': 'nsrp-form-1.pdf', 'sizeBytes': 240000},
                  ],
                  onSaveNsrp: (_) async {}, onRebuildNsrp: () {},
                  translate: (v) => v,
                  onSavePersonalDetails: () async {}, onEditQualifications: () {},
                  primary: const Color(0xFF006D37), textDark: Colors.black, textLight: Colors.grey,
                ),
              ),
            ),
          ));
          await base.shot(tester, key, name);
        });
      }
    }
  }
}
