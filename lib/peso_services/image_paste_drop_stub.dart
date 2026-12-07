import 'image_paste_drop.dart';

bool get supported => false;

void Function() listen({
  required void Function(List<PastedImage> images) onImages,
  required void Function(bool dragging) onDragging,
}) => () {};

Future<List<PastedImage>> readClipboard() async => const [];
