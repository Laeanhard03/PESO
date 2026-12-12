import 'package:flutter/material.dart';

import '../peso_ui/Admin/admin_ui.dart';
import '../peso_ui/User/user_ui.dart';

/// Replaces the current workspace while retaining the authenticated account.
/// The server remains responsible for authorizing all administrator actions.
void replaceWithAdminWorkspace(NavigatorState navigator) {
  navigator.pushReplacement<void, void>(
    MaterialPageRoute<void>(
      builder: (_) => AdminDashboard(
        onSwitchToUser: () => replaceWithUserWorkspace(navigator),
      ),
    ),
  );
}

void replaceWithUserWorkspace(NavigatorState navigator) {
  navigator.pushReplacement<void, void>(
    MaterialPageRoute<void>(
      builder: (_) => UserProfile(
        onSwitchToAdmin: () => replaceWithAdminWorkspace(navigator),
      ),
    ),
  );
}
