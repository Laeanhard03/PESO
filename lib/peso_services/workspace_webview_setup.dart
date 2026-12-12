import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'workspace_webview_android_stub.dart'
    if (dart.library.io) 'workspace_webview_android.dart'
    as android;

/// Native WebView settings shared by the NSRP form and the resume builder.
///
/// Without these, two buttons in the embedded React pages look dead on the
/// phone app: "Change Photo" (Android WebViews ignore `<input type=file>`
/// unless the app opens a file chooser) and any `window.alert` message
/// (WebViews do not show JavaScript dialogs on their own). Flutter Web uses
/// an iframe, where the browser already handles both.
Future<void> configureWorkspaceWebView(
  WebViewController controller, {
  required BuildContext? Function() contextOf,
}) async {
  if (kIsWeb) return;
  try {
    await controller.setOnJavaScriptAlertDialog((request) async {
      final context = contextOf();
      if (context == null || !context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          content: Text(request.message),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    });
  } catch (error) {
    debugPrint('[WORKSPACE] JavaScript dialogs unavailable: $error');
  }
  await android.enableWorkspaceFileChooser(controller);
}
