import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'image_paste_drop.dart';

bool get supported => true;

Future<PastedImage> _fromBlob(web.Blob blob, String name) async {
  final buffer = await blob.arrayBuffer().toDart;
  return PastedImage(
    name: name,
    bytes: buffer.toDart.asUint8List(),
    mimeType: blob.type,
  );
}

Future<List<PastedImage>> _fromFiles(web.FileList files) async {
  final images = <PastedImage>[];
  for (var index = 0; index < files.length; index++) {
    final file = files.item(index);
    if (file == null) continue;
    images.add(
      await _fromBlob(file, file.name.isEmpty ? 'pasted-image' : file.name),
    );
  }
  return images;
}

bool _carriesFiles(web.DataTransfer? transfer) =>
    transfer != null &&
    transfer.types.toDart.any((type) => type.toDart == 'Files');

void Function() listen({
  required void Function(List<PastedImage> images) onImages,
  required void Function(bool dragging) onDragging,
}) {
  final onPaste = (web.ClipboardEvent event) {
    final files = event.clipboardData?.files;
    // Plain text paste stays with the text field.
    if (files == null || files.length == 0) return;
    event.preventDefault();
    _fromFiles(files).then(onImages);
  }.toJS;
  final onDragOver = (web.DragEvent event) {
    if (!_carriesFiles(event.dataTransfer)) return;
    // Needed so the browser does not open the image in the tab.
    event.preventDefault();
    onDragging(true);
  }.toJS;
  final onDragLeave = (web.DragEvent event) {
    // relatedTarget is null when the pointer leaves the page.
    if (event.relatedTarget == null) onDragging(false);
  }.toJS;
  final onDrop = (web.DragEvent event) {
    final files = event.dataTransfer?.files;
    if (files == null || files.length == 0) return;
    event.preventDefault();
    onDragging(false);
    _fromFiles(files).then(onImages);
  }.toJS;
  web.window
    ..addEventListener('paste', onPaste)
    ..addEventListener('dragover', onDragOver)
    ..addEventListener('dragleave', onDragLeave)
    ..addEventListener('drop', onDrop);
  return () {
    web.window
      ..removeEventListener('paste', onPaste)
      ..removeEventListener('dragover', onDragOver)
      ..removeEventListener('dragleave', onDragLeave)
      ..removeEventListener('drop', onDrop);
  };
}

Future<List<PastedImage>> readClipboard() async {
  final items = await web.window.navigator.clipboard.read().toDart;
  for (final item in items.toDart) {
    for (final type in item.types.toDart) {
      final mimeType = type.toDart;
      if (!mimeType.startsWith('image/')) continue;
      final blob = await item.getType(mimeType).toDart;
      return [await _fromBlob(blob, 'clipboard-image')];
    }
  }
  return const [];
}
