import 'dart:typed_data';

import 'image_paste_drop_stub.dart'
    if (dart.library.js_interop) 'image_paste_drop_web.dart'
    as platform;

/// An image the admin pasted (Ctrl+V), dropped, or read from the clipboard.
/// It stays in memory only.
class PastedImage {
  const PastedImage({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String mimeType;
}

/// Whether this platform supports Ctrl+V and drag and drop of images.
bool get imagePasteDropSupported => platform.supported;

/// Listens for images pasted (Ctrl+V) or dropped anywhere on the page.
/// Returns a function that stops listening.
void Function() listenForPastedOrDroppedImages({
  required void Function(List<PastedImage> images) onImages,
  required void Function(bool dragging) onDragging,
}) => platform.listen(onImages: onImages, onDragging: onDragging);

/// Reads an image from the clipboard after a button press (the browser may
/// ask for permission). Empty when the clipboard has no image.
Future<List<PastedImage>> readClipboardImages() => platform.readClipboard();
