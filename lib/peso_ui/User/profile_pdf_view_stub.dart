import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// PDF preview outside the browser. On Android the pages are drawn by the
/// phone's built-in PDF renderer (MainActivity, channel "jobkonek/pdf");
/// the PDF never leaves the app.
class ProfilePdfView extends StatefulWidget {
  const ProfilePdfView({super.key, required this.bytes});
  final Uint8List bytes;

  static const channel = MethodChannel('jobkonek/pdf');

  @override
  State<ProfilePdfView> createState() => _ProfilePdfViewState();
}

class _ProfilePdfViewState extends State<ProfilePdfView> {
  Future<List<Uint8List>>? _pages;

  bool get _supported => Platform.isAndroid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_supported && _pages == null) _pages = _render();
  }

  @override
  void didUpdateWidget(covariant ProfilePdfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_supported && !identical(oldWidget.bytes, widget.bytes)) {
      _pages = _render();
    }
  }

  Future<List<Uint8List>> _render() async {
    final view = View.of(context);
    final width = (view.physicalSize.width).clamp(720, 1600).round();
    final pages = await ProfilePdfView.channel.invokeListMethod<Uint8List>(
      'render',
      <String, Object>{'bytes': widget.bytes, 'width': width, 'maxPages': 20},
    );
    return pages ?? const <Uint8List>[];
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return const Center(
        child: Text(
          'Open or download the PDF using your browser to preview it.',
        ),
      );
    }
    return FutureBuilder<List<Uint8List>>(
      future: _pages,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final pages = snapshot.data ?? const <Uint8List>[];
        if (snapshot.hasError || pages.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'This PDF could not be shown on this phone.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => setState(() => _pages = _render()),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }
        // Pinch to zoom; pages scroll vertically like a PDF reader.
        return InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: ListView.separated(
            key: const Key('android-pdf-pages'),
            padding: const EdgeInsets.all(8),
            itemCount: pages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, index) => DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Image.memory(
                pages[index],
                fit: BoxFit.fitWidth,
                gaplessPlayback: true,
                semanticLabel: 'Page ${index + 1} of ${pages.length}',
              ),
            ),
          ),
        );
      },
    );
  }
}

class ProfilePdfDownload {
  static Future<bool> openForPrint(Uint8List bytes) async => false;
  static Future<bool> openInNewTab(
    Uint8List bytes, {
    String mimeType = 'application/pdf',
  }) async => false;
  static Future<bool> save(Uint8List bytes, String fileName) async => false;
}
