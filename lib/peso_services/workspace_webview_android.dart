import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Opens the phone's file picker when the embedded page asks for a file
/// (the resume builder's "Change Photo"). Other platforms are unchanged.
Future<void> enableWorkspaceFileChooser(WebViewController controller) async {
  final platform = controller.platform;
  if (platform is! AndroidWebViewController) return;
  try {
    await platform.setOnShowFileSelector((params) async {
      final wantsImages = params.acceptTypes.any(
        (type) => type.toLowerCase().contains('image'),
      );
      final picked = await FilePicker.platform.pickFiles(
        type: wantsImages ? FileType.custom : FileType.any,
        allowedExtensions: wantsImages
            ? const ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']
            : null,
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
      );
      if (picked == null) return const <String>[];
      return picked.files
          .map((file) => file.path)
          .whereType<String>()
          .map((path) => Uri.file(path).toString())
          .toList();
    });
  } catch (error) {
    debugPrint('[WORKSPACE] Android file chooser unavailable: $error');
  }
}
