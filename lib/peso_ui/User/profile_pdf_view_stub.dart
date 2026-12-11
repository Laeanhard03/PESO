import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

/// PDF preview outside the browser. On Android the pages are drawn by the
/// phone's built-in PDF renderer (MainActivity, channel "jobkonek/pdf");
/// the PDF never leaves the app. Desktop uses pdfrx for mouse pan/zoom.
class ProfilePdfView extends StatefulWidget {
  const ProfilePdfView({super.key, required this.bytes, this.interactive = false});
  final Uint8List bytes;
  final bool interactive;

  static const channel = MethodChannel('jobkonek/pdf');

  @override
  State<ProfilePdfView> createState() => _ProfilePdfViewState();
}

class _ProfilePdfViewState extends State<ProfilePdfView> {
  Future<List<Uint8List>>? _pages;
  final PdfViewerController _pdfController = PdfViewerController();

  bool get _isAndroid => Platform.isAndroid;
  bool get _useDesktopPdf => !_isAndroid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isAndroid && _pages == null) _pages = _render();
  }

  @override
  void didUpdateWidget(covariant ProfilePdfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isAndroid && !identical(oldWidget.bytes, widget.bytes)) {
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

  void _zoomBy(double factor) {
    if (!_pdfController.isReady) return;
    final center = _pdfController.viewSize.center(Offset.zero);
    final next = (_pdfController.currentZoom * factor).clamp(0.5, 6.0);
    _pdfController.setZoom(center, next);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive || !_useDesktopPdf) return;
    if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
      _zoomBy(event.scrollDelta.dy < 0 ? 1.12 : 0.9);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_useDesktopPdf) {
      final viewer = PdfViewer.data(
        widget.bytes,
        sourceName: 'document.pdf',
        controller: _pdfController,
        params: PdfViewerParams(
          panEnabled: true,
          scaleEnabled: true,
          backgroundColor: const Color(0xFFF4F6F5),
        ),
      );
      if (!widget.interactive) return viewer;
      return Stack(
        children: [
          Positioned.fill(child: Listener(onPointerSignal: _handlePointerSignal, child: viewer)),
          Positioned(
            right: 12,
            bottom: 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(icon: const Icon(Icons.zoom_out, color: Colors.white), tooltip: 'Zoom out', onPressed: () => _zoomBy(0.9)),
                  IconButton(icon: const Icon(Icons.center_focus_strong, color: Colors.white), tooltip: 'Reset zoom', onPressed: () {
                    if (_pdfController.isReady) {
                      _pdfController.setZoom(_pdfController.viewSize.center(Offset.zero), 1.0);
                    }
                  }),
                  IconButton(icon: const Icon(Icons.zoom_in, color: Colors.white), tooltip: 'Zoom in', onPressed: () => _zoomBy(1.12)),
                ],
              ),
            ),
          ),
        ],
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
        return InteractiveViewer(
          minScale: widget.interactive ? 0.5 : 1,
          maxScale: widget.interactive ? 6 : 4,
          panEnabled: true,
          scaleEnabled: true,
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
