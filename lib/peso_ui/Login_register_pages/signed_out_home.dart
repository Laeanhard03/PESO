import 'package:flutter/widgets.dart';

import '../../peso_services/app_install_mode.dart';
import '../Landingpage/landingpage_ui.dart';
import 'auth_ui.dart';

/// Where a signed-out person lands. The installed app has no public website
/// pages, only sign in and create account; the website in a browser keeps
/// its landing page.
Widget signedOutHome() =>
    AppInstallMode.isInstalledApp ? const AuthPage() : const LandingPage();
