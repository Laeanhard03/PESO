// Web-only PDF preview. The Blob stays in this browser and is released on close.
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class ProfilePdfView extends StatefulWidget {
  const ProfilePdfView({super.key, required this.bytes, this.interactive = false});
  final Uint8List bytes;
  final bool interactive;
  @override
  State<ProfilePdfView> createState() => _ProfilePdfViewState();
}

class _ProfilePdfViewState extends State<ProfilePdfView> {
  final PdfViewerController _controller = PdfViewerController();
  late String _objectUrl;

  @override
  void initState() {
    super.initState();
    _objectUrl = _createObjectUrl();
  }

  String _createObjectUrl() => html.Url.createObjectUrlFromBlob(
        html.Blob(<dynamic>[widget.bytes], 'application/pdf'),
      );

  @override
  void didUpdateWidget(covariant ProfilePdfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      html.Url.revokeObjectUrl(_objectUrl);
      _objectUrl = _createObjectUrl();
    }
  }

  @override
  void dispose() {
    html.Url.revokeObjectUrl(_objectUrl);
    super.dispose();
  }

  void _zoomBy(double factor) {
    if (!_controller.isReady) return;
    final center = _controller.viewSize.center(Offset.zero);
    final next = (_controller.currentZoom * factor).clamp(0.5, 6.0);
    _controller.setZoom(center, next);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive) return;
    if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
      _zoomBy(event.scrollDelta.dy < 0 ? 1.12 : 0.9);
    }
  }

  Widget _buildIframe() => HtmlElementView.fromTagName(
        key: ValueKey<String>(_objectUrl),
        tagName: 'iframe',
        onElementCreated: (Object element) {
          (element as html.IFrameElement)
            ..src = _objectUrl
            ..style.width = '100%'
            ..style.height = '100%'
            ..style.border = '0'
            ..title = 'Private PDF preview';
        },
      );

  @override
  Widget build(BuildContext context) {
    if (!widget.interactive) return _buildIframe();
    final viewer = PdfViewer.data(
      widget.bytes,
      sourceName: 'document.pdf',
      controller: _controller,
      params: const PdfViewerParams(
        panEnabled: true,
        scaleEnabled: true,
        backgroundColor: Color(0xFFF4F6F5),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(onPointerSignal: _handlePointerSignal, child: viewer),
        ),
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
                IconButton(
                  icon: const Icon(Icons.zoom_out, color: Colors.white),
                  tooltip: 'Zoom out',
                  onPressed: () => _zoomBy(0.9),
                ),
                IconButton(
                  icon: const Icon(Icons.center_focus_strong, color: Colors.white),
                  tooltip: 'Reset zoom',
                  onPressed: () {
                    if (_controller.isReady) {
                      _controller.setZoom(_controller.viewSize.center(Offset.zero), 1.0);
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.zoom_in, color: Colors.white),
                  tooltip: 'Zoom in',
                  onPressed: () => _zoomBy(1.12),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class ProfilePdfDownload {
  static Future<bool> openForPrint(Uint8List bytes) async {
    final url = html.Url.createObjectUrlFromBlob(
      html.Blob(<dynamic>[bytes], 'application/pdf'),
    );
    try {
      html.window.open(url, '_blank');
      await Future<void>.delayed(const Duration(minutes: 1));
      return true;
    } catch (_) {
      return false;
    } finally {
      html.Url.revokeObjectUrl(url);
    }
  }

  static Future<bool> openInNewTab(
    Uint8List bytes, {
    String mimeType = 'application/pdf',
  }) async {
    final url = html.Url.createObjectUrlFromBlob(
      html.Blob(<dynamic>[bytes], mimeType),
    );
    try {
      html.window.open(url, '_blank');
    } catch (_) {
      html.Url.revokeObjectUrl(url);
      return false;
    }
    Future<void>.delayed(
      const Duration(minutes: 30),
      () => html.Url.revokeObjectUrl(url),
    );
    return true;
  }

  static Future<bool> save(Uint8List bytes, String fileName) async {
    final url = html.Url.createObjectUrlFromBlob(
      html.Blob(<dynamic>[bytes], 'application/pdf'),
    );
    try {
      final anchor = html.AnchorElement(href: url)
        ..download = fileName
        ..style.display = 'none';
      html.document.body?.append(anchor);
      anchor.click();
      anchor.remove();
      await Future<void>.delayed(const Duration(seconds: 2));
      return true;
    } catch (_) {
      return false;
    } finally {
      html.Url.revokeObjectUrl(url);
    }
  }
}
