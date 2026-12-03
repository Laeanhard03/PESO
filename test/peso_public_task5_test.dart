import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:peso_prototype/peso_ui/Landingpage/peso_public_services.dart';
import 'package:peso_prototype/peso_ui/Landingpage/landingpage_ui.dart';
import 'package:peso_prototype/peso_ui/Landingpage/jobkonek_tutorial.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_images.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/reusable_ui.dart';
import 'package:peso_prototype/peso_ui/Reusable_Designs/peso_theme.dart';

void main() {
  void setSize(WidgetTester tester, double width, double height) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, height);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Widget servicesApp() => const MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: PesoPublicServices())),
  );

  testWidgets('Navbar theme toggle switches app themes on desktop and mobile', (
    tester,
  ) async {
    addTearDown(() => PesoTheme.themeMode.value = ThemeMode.light);

    Widget themedApp() => ValueListenableBuilder<ThemeMode>(
      valueListenable: PesoTheme.themeMode,
      builder: (context, mode, _) => MaterialApp(
        theme: PesoTheme.light,
        darkTheme: PesoTheme.dark,
        themeMode: mode,
        home: Scaffold(
          appBar: AdaptiveNavBar(activeIndex: 0, onTabSelected: (_) {}),
          body: Builder(
            builder: (context) => ColoredBox(
              key: const Key('theme-mode-probe'),
              color: Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
        ),
      ),
    );

    for (final width in <double>[1280, 900, 390, 320]) {
      setSize(tester, width, 850);
      PesoTheme.themeMode.value = ThemeMode.light;
      await tester.pumpWidget(themedApp());
      final darkModeButton = find.byKey(
        Key(width < 850 ? 'theme-mode-toggle' : 'theme-mode-dark'),
      );
      final lightModeButton = find.byKey(
        Key(width < 850 ? 'theme-mode-toggle' : 'theme-mode-light'),
      );
      expect(
        Theme.of(tester.element(find.byKey(const Key('theme-mode-probe'))))
            .brightness,
        Brightness.light,
      );
      expect(find.byTooltip('Switch to dark mode'), findsOneWidget);

      await tester.tap(darkModeButton);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byKey(const Key('theme-mode-probe'))))
            .brightness,
        Brightness.dark,
      );
      expect(find.byTooltip('Switch to light mode'), findsOneWidget);

      await tester.tap(lightModeButton);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byKey(const Key('theme-mode-probe'))))
            .brightness,
        Brightness.light,
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'Navbar overflow at $width',
      );
    }

    PesoTheme.themeMode.value = ThemeMode.light;
  });

  test(
    'Service catalog has sources, unique identifiers, and requested programs',
    () {
      final services = PesoPublicServices.catalog;
      expect(services.length, greaterThanOrEqualTo(18));
      expect(services.map((s) => s.code).toSet().length, services.length);
      for (final service in services) {
        final uri = Uri.parse(service.sourceUrl);
        expect(uri.scheme, 'https');
        expect(uri.host, isNotEmpty);
        expect(uri.host.endsWith('.phx'), isFalse);
        expect(service.details, isNotEmpty);
        expect(service.group, isNotEmpty);
      }
      expect(services.any((s) => s.code == 'SEAP'), isTrue);
      expect(services.any((s) => s.code == 'GIP'), isTrue);
      expect(services.any((s) => s.code == 'SPES'), isTrue);
      expect(services.any((s) => s.code == 'ofw-reintegration'), isFalse);
      expect(
        services.any((s) => s.title.toLowerCase().contains('returning ofw')),
        isFalse,
      );
    },
  );

  testWidgets('Services are searchable and GIP details open on mobile', (
    tester,
  ) async {
    setSize(tester, 390, 850);
    await tester.pumpWidget(servicesApp());
    expect(find.byKey(const Key('service-card-SEAP')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('peso-service-search')), 'GIP');
    await tester.pump();
    expect(find.byKey(const Key('service-card-GIP')), findsOneWidget);
    expect(find.byKey(const Key('service-card-SPES')), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('service-card-GIP')),
        matching: find.text('View details'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('service-detail-GIP')), findsOneWidget);
    expect(find.text('Availability in Montalban'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('service-detail-GIP')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop service categories filter correctly', (tester) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(servicesApp());
    expect(find.byKey(const Key('service-card-job-matching')), findsOneWidget);
    await tester.tap(find.text('Programs & benefits'));
    await tester.pump();
    expect(find.byKey(const Key('service-card-job-matching')), findsNothing);
    expect(find.byKey(const Key('service-card-GIP')), findsOneWidget);
    expect(find.byKey(const Key('service-card-SEAP')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Footer SEAP and GIP shortcuts work on narrow mobile', (
    tester,
  ) async {
    setSize(tester, 320, 760);
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GlobalFooter(
              pesoGreen: Colors.green,
              onTabSelected: (_) {},
              onServiceRequested: (value) => opened = value,
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('SEAP'));
    await tester.tap(find.text('SEAP'));
    await tester.pump();
    expect(opened, 'SEAP');
    await tester.ensureVisible(find.text('GIP'));
    await tester.tap(find.text('GIP'));
    await tester.pump();
    expect(opened, 'GIP');
    expect(find.text('Official Montalban LGU Website ?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Footer email is clickable and layout survives zoom-sized widths',
    (tester) async {
      for (final width in <double>[1920, 1280, 1024, 768, 560, 520, 390, 320]) {
        setSize(tester, width, 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: GlobalFooter(
                  pesoGreen: Colors.green,
                  onTabSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final email = find.byKey(const Key('footer-email-link'));
        expect(
          email,
          findsOneWidget,
          reason: 'Footer email should be linked at width $width',
        );
        expect(tester.widget<InkWell>(email).onTap, isNotNull);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Footer overflow at width $width',
        );
      }
    },
  );
  testWidgets('Footer email launches the expected mailto address', (
    tester,
  ) async {
    setSize(tester, 1280, 900);
    String? launchedUrl;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'launch') {
            launchedUrl =
                (call.arguments as Map<dynamic, dynamic>)['url'] as String?;
            return true;
          }
          return false;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GlobalFooter(pesoGreen: Colors.green, onTabSelected: (_) {}),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('footer-email-link')));
    await tester.pumpAndSettle();
    expect(launchedUrl, 'mailto:peso.rod@gmail.com');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Footer quick links use three columns on mobile and preserve the main sections',
    (tester) async {
      setSize(tester, 390, 850);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: GlobalFooter(
                pesoGreen: Colors.green,
                onTabSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final quickLinks = tester.getTopLeft(find.text('Quick Links'));
      final contact = tester.getTopLeft(find.text('Contact Us'));
      expect(quickLinks.dx, closeTo(contact.dx, 1));

      final home = tester.getTopLeft(find.text('Home'));
      final jobs = tester.getTopLeft(find.text('Jobs'));
      final gallery = tester.getTopLeft(find.text('Gallery'));
      final about = tester.getTopLeft(find.text('About'));
      final seap = tester.getTopLeft(find.text('SEAP'));
      final gip = tester.getTopLeft(find.text('GIP'));

      expect(home.dx, lessThan(jobs.dx));
      expect(jobs.dx, lessThan(gallery.dx));
      expect(home.dx, closeTo(about.dx, 1));
      expect(jobs.dx, closeTo(seap.dx, 1));
      expect(gallery.dx, closeTo(gip.dx, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PESO photographs are valid bundled image assets', (
    tester,
  ) async {
    await tester.pumpWidget(servicesApp());
    expect(PesoImageAssets.gallery.length, greaterThanOrEqualTo(20));
    expect(
      PesoImageAssets.gallery.toSet().length,
      PesoImageAssets.gallery.length,
    );
    expect(PesoImageAssets.partnerLogos.length, 15);
    for (final path in [
      ...PesoImageAssets.gallery,
      PesoImageAssets.aboutBanner,
    ]) {
      final bytes = await rootBundle.load(path);
      expect(bytes.lengthInBytes, greaterThan(20000));
      expect(bytes.getUint8(0), 0xff);
      expect(bytes.getUint8(1), 0xd8);
    }
    for (final partner in PesoImageAssets.partnerLogos) {
      final bytes = await rootBundle.load(partner.asset);
      expect(bytes.lengthInBytes, greaterThan(1024), reason: partner.asset);
    }
  });

  testWidgets('Home explains the real workflow and has practical FAQs', (
    tester,
  ) async {
    setSize(tester, 390, 850);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.byKey(const Key('jobkonek-how-it-works')), findsOneWidget);
    expect(find.text('STEP 1 OF 4'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('jobkonek-how-it-works')),
        matching: find.text('Create your account'),
      ),
      findsOneWidget,
    );
    expect(find.text('Next step'), findsOneWidget);
    await Scrollable.ensureVisible(
      tester.element(find.text('Next step')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next step'));
    await tester.pumpAndSettle();
    expect(find.text('STEP 2 OF 4'), findsOneWidget);
    expect(find.text('Complete your profile and documents'), findsOneWidget);
    expect(
      find.textContaining(
        'Only green-highlighted labels in NSRP Form 1 are required',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('jobkonek-tutorial-screenshot-1')),
      findsOneWidget,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('3. Find a suitable opportunity')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('3. Find a suitable opportunity'));
    await tester.pumpAndSettle();
    expect(find.text('STEP 3 OF 4'), findsOneWidget);
    expect(find.text('Find a suitable opportunity'), findsOneWidget);
    expect(
      find.textContaining(
        'does not guarantee eligibility, referral, interview, or hiring',
      ),
      findsOneWidget,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('4. Apply and track your progress')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('4. Apply and track your progress'));
    await tester.pumpAndSettle();
    expect(find.text('STEP 4 OF 4'), findsOneWidget);
    expect(find.text('Finish & explore jobs'), findsOneWidget);
    expect(find.byKey(const Key('jobkonek-faq')), findsOneWidget);
    expect(find.text('Frequently Asked Questions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home ticker is spaced below the hero', (tester) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pumpAndSettle();

    final hero = find.byType(HeroSection);
    final ticker = find.byKey(const Key('home-ticker'));
    expect(hero, findsOneWidget);
    expect(ticker, findsOneWidget);
    final gap = tester.getTopLeft(ticker).dy - tester.getBottomLeft(hero).dy;
    expect(gap, greaterThanOrEqualTo(20));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Landing back-to-top button follows the scroll position', (
    tester,
  ) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pumpAndSettle();

    final backToTop = find.byKey(const Key('landing-scroll-to-top'));
    expect(backToTop, findsNothing);

    await tester.ensureVisible(
      find.text('© 2026 Developed by Josh Lander Ferrea. All Rights Reserved.'),
    );
    await tester.pumpAndSettle();
    expect(backToTop, findsOneWidget);

    await tester.tap(backToTop);
    await tester.pumpAndSettle();
    expect(backToTop, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Download section matches the Android install walkthrough', (
    tester,
  ) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pumpAndSettle();

    final downloadSection = find.byKey(const Key('peso-download-app'));
    expect(downloadSection, findsOneWidget);
    await tester.ensureVisible(downloadSection);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: downloadSection,
        matching: find.text('Get the PESO JobKonek app'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('For Android phones (Android 8.0 or newer)'),
      findsOneWidget,
    );
    expect(find.text('How to install'), findsOneWidget);
    expect(find.text('Scan or open the link'), findsOneWidget);
    expect(find.text('Download PESO-JobKonek.apk'), findsOneWidget);
    expect(find.text('Install the app'), findsOneWidget);
    expect(
      find.descendant(
        of: downloadSection,
        matching: find.text('Create your account'),
      ),
      findsOneWidget,
    );
    expect(find.text('Copy link'), findsNothing);
    expect(find.text('Download for Android'), findsOneWidget);
    final desktopQrRect = tester.getRect(
      find.byKey(const Key('peso-download-qr-code')),
    );
    final desktopDownloadButtonRect = tester.getRect(
      find.byKey(const Key('peso-download-android-button')),
    );
    expect(desktopQrRect.bottom, lessThan(desktopDownloadButtonRect.top));
    expect(
      desktopQrRect.center.dx,
      closeTo(desktopDownloadButtonRect.center.dx, 1),
    );
    expect(find.byKey(const Key('download-left-slide-reveal')), findsOneWidget);
    expect(
      find.byKey(const Key('download-right-slide-reveal')),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('download-install-heading-slide-reveal'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    setSize(tester, 320, 760);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('peso-download-app')));
    await tester.pumpAndSettle();
    expect(find.text('Get the PESO JobKonek app'), findsOneWidget);
    final mobileQrRect = tester.getRect(
      find.byKey(const Key('peso-download-qr-code')),
    );
    final mobileDownloadButtonRect = tester.getRect(
      find.byKey(const Key('peso-download-android-button')),
    );
    expect(mobileQrRect.bottom, lessThan(mobileDownloadButtonRect.top));
    expect(
      mobileQrRect.center.dx,
      closeTo(mobileDownloadButtonRect.center.dx, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Four real walkthrough screenshots are bundled and can be enlarged on mobile',
    (tester) async {
      setSize(tester, 320, 760);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: JobKonekTutorial(onExploreJobs: () {}),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      const paths = [
        'lib/assets/jobkonek_guide_account.jpg',
        'lib/assets/jobkonek_guide_nsrp.jpg',
        'lib/assets/jobkonek_guide_jobs.jpg',
        'lib/assets/jobkonek_guide_outcomes.jpg',
      ];
      for (final path in paths) {
        final image = await rootBundle.load(path);
        expect(image.lengthInBytes, greaterThan(10000), reason: path);
        expect(image.getUint8(0), 0xff);
        expect(image.getUint8(1), 0xd8);
      }
      expect(
        find.byKey(const ValueKey<String>('jobkonek-tutorial-screenshot-0')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const Key('jobkonek-tutorial-enlarge')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('jobkonek-tutorial-enlarge')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close screen preview'), findsOneWidget);
      await tester.tap(find.byTooltip('Close screen preview'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Gallery and About navigation render on desktop', (tester) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pump(const Duration(milliseconds: 800));
    tester.widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar)).onTabSelected(2);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('PESO Montalban in Action'), findsOneWidget);
    tester.widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar)).onTabSelected(4);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('About JobKonek'), findsOneWidget);
    expect(find.text('The JobKonek Advantage'), findsOneWidget);
    expect(
      find.text(
        'Built specifically for Rodriguez, Rizal jobseekers and PESO Montalban coordinators.',
      ),
      findsOneWidget,
    );
    expect(find.text('01 • SMART MATCH'), findsOneWidget);
    expect(find.text('02 • UPSKILLING'), findsOneWidget);
    expect(find.text('03 • COMPLIANT'), findsOneWidget);
    final firstFeatureIcon = find.byKey(
      const ValueKey<String>('about-feature-icon-0'),
    );
    await tester.ensureVisible(firstFeatureIcon);
    await tester.pumpAndSettle();
    final iconAnimation = find.descendant(
      of: firstFeatureIcon,
      matching: find.byType(AnimatedContainer),
    );
    final idleIcon = tester.widget<AnimatedContainer>(iconAnimation);
    final idleColor = (idleIcon.decoration! as BoxDecoration).color;
    final iconCenter = tester.getCenter(firstFeatureIcon);
    final iconMouseRegion = tester.widget<MouseRegion>(
      find.descendant(of: firstFeatureIcon, matching: find.byType(MouseRegion)),
    );
    iconMouseRegion.onEnter!(PointerEnterEvent(position: iconCenter));
    await tester.pump(const Duration(milliseconds: 250));
    final hoveredIcon = tester.widget<AnimatedContainer>(iconAnimation);
    expect(hoveredIcon.transform!.getTranslation().y, lessThan(0));
    expect((hoveredIcon.decoration! as BoxDecoration).color, isNot(idleColor));
    await tester.ensureVisible(find.text('Project Developers'));
    await tester.pumpAndSettle();
    final developerCardRects = List<Rect>.generate(
      4,
      (index) =>
          tester.getRect(find.byKey(ValueKey<String>('developer-card-$index'))),
    );
    for (final rect in developerCardRects.skip(1)) {
      expect(rect.top, closeTo(developerCardRects.first.top, 1));
      expect(rect.height, closeTo(developerCardRects.first.height, 1));
    }
    final firstDeveloperCardFinder = find.byKey(
      const ValueKey<String>('developer-card-0'),
    );
    final developerCardAnimation = find
        .descendant(
          of: firstDeveloperCardFinder,
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final developerMouseRegion = tester.widget<MouseRegion>(
      find
          .descendant(
            of: firstDeveloperCardFinder,
            matching: find.byType(MouseRegion),
          )
          .first,
    );
    developerMouseRegion.onEnter!(
      PointerEnterEvent(position: tester.getCenter(firstDeveloperCardFinder)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    final hoveredDeveloperCard = tester.widget<AnimatedContainer>(
      developerCardAnimation,
    );
    final hoveredDecoration = hoveredDeveloperCard.decoration! as BoxDecoration;
    expect(hoveredDeveloperCard.transform!.getTranslation().y, lessThan(0));
    expect(hoveredDecoration.border!.top.color, PesoTokens.brandGreen);
    expect(hoveredDecoration.boxShadow, isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Gallery and About navigation render on mobile', (tester) async {
    setSize(tester, 375, 810);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pump(const Duration(milliseconds: 800));
    tester
        .widget<MobileBottomNavBar>(find.byType(MobileBottomNavBar))
        .onTabSelected(2);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('PESO Montalban in Action'), findsOneWidget);
    tester
        .widget<MobileBottomNavBar>(find.byType(MobileBottomNavBar))
        .onTabSelected(4);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('About JobKonek'), findsOneWidget);
    await tester.ensureVisible(find.text('The JobKonek Advantage'));
    await tester.pumpAndSettle();
    expect(find.text('03 • COMPLIANT'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('developer-card-3')),
    );
    await tester.pumpAndSettle();
    final mobileDeveloperCardRects = List<Rect>.generate(
      4,
      (index) =>
          tester.getRect(find.byKey(ValueKey<String>('developer-card-$index'))),
    );
    for (final rect in mobileDeveloperCardRects.skip(1)) {
      expect(rect.height, closeTo(mobileDeveloperCardRects.first.height, 1));
    }
    expect(
      mobileDeveloperCardRects.last.top,
      greaterThan(mobileDeveloperCardRects.first.top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Developer cards have readable text and animated glow in dark mode',
    (tester) async {
      setSize(tester, 1280, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: PesoTheme.light,
          darkTheme: PesoTheme.dark,
          themeMode: ThemeMode.dark,
          home: const LandingPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      tester
          .widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar))
          .onTabSelected(4);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.ensureVisible(find.text('Project Developers'));
      await tester.pump(const Duration(milliseconds: 800));

      final developerNames = <String>[
        'Josh Lander Ferrera',
        'Lovely Anne C. Ilaya',
        'Edward Marcelino',
        'John Paul Cesneros',
      ];
      for (final name in developerNames) {
        final frame = tester.widget<Container>(
          find.byKey(ValueKey<String>('developer-card-frame-$name')),
        );
        final decoration = frame.decoration! as BoxDecoration;
        expect(decoration.border!.top.color, isNot(PesoTheme.darkBorder));
        expect(decoration.boxShadow, isNotEmpty);
      }

      final darkRoleStyle = tester
          .widget<Text>(find.text('Full Stack & Lead UI/UX Designer'))
          .style!;
      final developerCardWidth = tester
          .widget<SizedBox>(
            find.byKey(const ValueKey<String>('developer-card-0')),
          )
          .width!;
      expect(darkRoleStyle.color, const Color(0xFF9BFFBD));
      expect(
        darkRoleStyle.fontSize,
        developerCardWidth < 260
            ? 12
            : developerCardWidth < 300
            ? 13
            : PesoTokens.labelLarge.fontSize,
      );
      final darkDescriptionStyle = tester
          .widget<Text>(
            find.text(
              'Creates intuitive design systems and accessible web interfaces while contributing to full-stack frontend development.',
            ),
          )
          .style!;
      expect(darkDescriptionStyle.color, const Color(0xFFE2F0E7));
      expect(
        darkDescriptionStyle.fontSize,
        developerCardWidth < 260
            ? 12
            : developerCardWidth < 300
            ? 13
            : PesoTokens.bodyMedium.fontSize,
      );

      final frameFinder = find.byKey(
        const ValueKey<String>('developer-card-frame-Josh Lander Ferrera'),
      );
      final initialBorder =
          (tester.widget<Container>(frameFinder).decoration! as BoxDecoration)
              .border!
              .top
              .color;
      await tester.pump(const Duration(milliseconds: 500));
      final animatedBorder =
          (tester.widget<Container>(frameFinder).decoration! as BoxDecoration)
              .border!
              .top
              .color;
      expect(animatedBorder, isNot(initialBorder));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Gallery category chips filter photos with a smooth transition', (
    tester,
  ) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pump(const Duration(milliseconds: 800));
    tester.widget<AdaptiveNavBar>(find.byType(AdaptiveNavBar)).onTabSelected(2);
    await tester.pumpAndSettle();

    expect(find.text('Mega Job Fair - PESO Assistance Desk'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Local Recruitment'));
    await tester.pumpAndSettle();
    expect(
      find.text('Local recruitment activity - PESO Montalban (1)'),
      findsOneWidget,
    );
    expect(find.text('Mega Job Fair - PESO Assistance Desk'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Mega Job Fair'));
    await tester.pumpAndSettle();
    expect(find.text('Mega Job Fair - PESO Assistance Desk'), findsOneWidget);
    expect(
      find.text('Local recruitment activity - PESO Montalban (1)'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home partner carousel has arrows and opens employer details', (
    tester,
  ) async {
    setSize(tester, 1280, 900);
    await tester.pumpWidget(const MaterialApp(home: LandingPage()));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.ensureVisible(find.text('Our Employer Partners'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('partner-carousel-previous')), findsOneWidget);
    expect(find.byKey(const Key('partner-carousel-next')), findsOneWidget);

    final puregold = find.byKey(const Key('partner-logo-puregold'));
    await tester.ensureVisible(puregold);
    await tester.pumpAndSettle();
    await tester.tap(puregold);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('partner-detail-puregold')), findsOneWidget);
    expect(find.text('Current PESO vacancies'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
