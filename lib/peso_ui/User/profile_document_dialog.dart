import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../peso_services/peso_api_client.dart';
import 'profile_pdf_view.dart';
import '../Reusable_Designs/peso_theme.dart';

/// Owner-authenticated PDF/image preview with no popups or signed file URL.
class ProfileDocumentDialog extends StatefulWidget {
  const ProfileDocumentDialog({
    super.key,
    required this.artifact,
    this.onReplacePdf,
    this.onEditNsrp,
    this.fetchBytes,
    this.startFullScreen = false,
    this.enableMousePanZoom = false,
  });
  final Map<String, dynamic> artifact;
  final Future<bool> Function()? onReplacePdf;
  final VoidCallback? onEditNsrp;

  /// Test seam for deterministic owner-checked bytes without network calls.
  final Future<Uint8List> Function(String artifactId)? fetchBytes;

  /// Opens the preview filling the whole window (used by the admin, who
  /// needs to read applicant forms closely).
  final bool startFullScreen;

  /// Enables mouse-wheel zoom + drag pan controls (admin desktop use).
  final bool enableMousePanZoom;

  @override
  State<ProfileDocumentDialog> createState() => _ProfileDocumentDialogState();
}

class _ProfileDocumentDialogState extends State<ProfileDocumentDialog> {
  Uint8List? _bytes;
  String? _loadError;
  bool _busy = true;
  bool _replacing = false;
  late bool _fullScreen = widget.startFullScreen;
  final TransformationController _transformController =
      TransformationController();
  String get _mimeType =>
      widget.artifact['mimeType']?.toString() ?? 'application/pdf';
  Color get _green => const Color(0xFF006D37);
  String get _fileName =>
      widget.artifact['fileName']?.toString() ?? 'document.pdf';
  String get _category => widget.artifact['category']?.toString() ?? '';
  bool get _isPdf =>
      widget.artifact['mimeType']?.toString() == 'application/pdf';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _busy = true;
        _loadError = null;
      });
    }
    try {
      final id = widget.artifact['id']?.toString() ?? '';
      if (id.isEmpty) throw StateError('This document has no saved file ID.');
      final bytes =
          await (widget.fetchBytes ?? PesoApiClient.readArtifactBytes)(id);
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _loadError = error is PesoApiException
            ? error.message
            : 'Unable to read this stored document. Please retry.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final saved = await ProfilePdfDownload.save(bytes, _fileName);
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Downloading this file requires a web browser.'),
        ),
      );
    }
  }

  Future<void> _editWithCanva() async {
    final bytes = _bytes;
    if (bytes == null) return;
    Future<bool>? editor;
    final approve = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit PDF in Canva'),
        content: const Text(
          'PESO will download a copy of your PDF and open the official Canva PDF editor. '
          'Sign in to Canva using Google if you choose, then upload the downloaded PDF. '
          'When finished, export it as a PDF and return to PESO to select Upload revised PDF. '
          'Your original remains private in PESO until you choose to upload a replacement.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              // This must happen directly in the confirmation-button handler;
              // otherwise browser popup blockers can stop Canva opening.
              editor = launchUrl(
                Uri.parse('https://www.canva.com/pdf-editor/'),
                mode: LaunchMode.platformDefault,
                webOnlyWindowName: '_blank',
              );
              Navigator.pop(context, true);
            },
            child: const Text('Download and open Canva'),
          ),
        ],
      ),
    );
    if (approve != true || !mounted) return;
    final saved = await ProfilePdfDownload.save(bytes, _fileName);
    final opened = await (editor ?? Future<bool>.value(false));
    if (mounted && (!saved || !opened)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !opened
                ? 'Could not open Canva. Visit canva.com/pdf-editor.'
                : 'PDF download did not start. Use Download PDF below.',
          ),
        ),
      );
    }
  }

  Future<void> _openInNewTab() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final opened = await ProfilePdfDownload.openInNewTab(
      bytes,
      mimeType: _mimeType,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open a new tab. Allow pop-ups for this site, or use Full screen.',
          ),
        ),
      );
    }
  }

  Future<void> _replace() async {
    if (_replacing || widget.onReplacePdf == null) return;
    setState(() => _replacing = true);
    try {
      final saved = await widget.onReplacePdf!();
      if (saved && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _replacing = false);
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _resetZoom() => _transformController.value = Matrix4.identity();

  void _zoomBy(double factor, {Offset? focalPoint}) {
    final current = _transformController.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(0.5, 6.0);
    final scale = next / (current == 0 ? 1 : current);
    if (focalPoint != null) {
      final focal = Matrix4.identity()
        ..translateByDouble(focalPoint.dx, focalPoint.dy, 0, 1);
      final invFocal = Matrix4.identity()
        ..translateByDouble(-focalPoint.dx, -focalPoint.dy, 0, 1);
      _transformController.value = _transformController.value.clone()
        ..multiply(focal)
        ..multiply(Matrix4.identity()..scaleByDouble(scale, scale, scale, 1))
        ..multiply(invFocal);
    } else {
      _transformController.value = _transformController.value.clone()
        ..multiply(Matrix4.identity()..scaleByDouble(scale, scale, scale, 1));
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.enableMousePanZoom) return;
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (dy == 0) return;
      final factor = dy < 0 ? 1.12 : 0.9;
      _zoomBy(factor, focalPoint: event.localPosition);
    }
  }

  Widget _buildPdfViewer(Uint8List bytes) {
    return ProfilePdfView(
      bytes: bytes,
      interactive: widget.enableMousePanZoom,
    );
  }

  Widget _buildImageViewer(Uint8List bytes) {
    final viewer = InteractiveViewer(
      transformationController:
          widget.enableMousePanZoom ? _transformController : null,
      minScale: widget.enableMousePanZoom ? 0.5 : 1,
      maxScale: widget.enableMousePanZoom ? 6 : 5,
      child: Image.memory(bytes, fit: BoxFit.contain),
    );
    if (!widget.enableMousePanZoom) return viewer;
    return Listener(onPointerSignal: _handlePointerSignal, child: viewer);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final canShowPdf = _isPdf && _bytes != null;
    return Dialog(
      insetPadding: _fullScreen
          ? EdgeInsets.zero
          : EdgeInsets.all(screen.width < 600 ? 10 : 25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_fullScreen ? 0 : 22),
      ),
      child: ConstrainedBox(
        constraints: _fullScreen
            ? BoxConstraints.tightFor(
                width: screen.width,
                height: screen.height,
              )
            : BoxConstraints(
                maxWidth: 1200,
                maxHeight: screen.height * .95,
                minHeight: screen.height < 600 ? 320 : 450,
              ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 14, 8, 10),
              child: Row(
                children: [
                  Icon(
                    _category == 'nsrp_form'
                        ? Icons.assignment_outlined
                        : Icons.picture_as_pdf_outlined,
                    color: _green,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Private document preview',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                          ),
                        ),
                        Text(
                          _fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.pesoTextSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.enableMousePanZoom && !_isPdf) ...[
                    IconButton(
                      key: const Key('document-zoom-out'),
                      icon: const Icon(Icons.zoom_out),
                      tooltip: 'Zoom out',
                      onPressed: _busy || _bytes == null ? null : () => _zoomBy(0.9),
                    ),
                    IconButton(
                      key: const Key('document-zoom-in'),
                      icon: const Icon(Icons.zoom_in),
                      tooltip: 'Zoom in',
                      onPressed: _busy || _bytes == null ? null : () => _zoomBy(1.12),
                    ),
                    IconButton(
                      key: const Key('document-zoom-reset'),
                      icon: const Icon(Icons.center_focus_strong_outlined),
                      tooltip: 'Reset zoom',
                      onPressed: _busy || _bytes == null ? null : _resetZoom,
                    ),
                  ],
                  if (kIsWeb)
                    IconButton(
                      key: const Key('document-open-new-tab'),
                      icon: const Icon(Icons.open_in_new),
                      tooltip: 'Open in new tab',
                      onPressed: _busy || _bytes == null ? null : _openInNewTab,
                    ),
                  IconButton(
                    key: const Key('document-fullscreen-toggle'),
                    icon: Icon(
                      _fullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    ),
                    tooltip: _fullScreen ? 'Exit full screen' : 'Full screen',
                    onPressed: () => setState(() => _fullScreen = !_fullScreen),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close preview',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Container(
                color: context.pesoInputSurface,
                child: _busy
                    ? const Center(child: CircularProgressIndicator())
                    : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(25),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline, size: 38),
                              const SizedBox(height: 10),
                              Text(_loadError!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              TextButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry loading document'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : canShowPdf
                    ? _buildPdfViewer(_bytes!)
                    : _bytes != null
                    ? _buildImageViewer(_bytes!)
                    : const Center(
                        child: Text('No document bytes were returned.'),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 9,
                children: [
                  if (_category == 'nsrp_form' && widget.onEditNsrp != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onEditNsrp?.call();
                      },
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Edit NSRP form'),
                    ),
                  if (widget.onReplacePdf != null &&
                      _category.startsWith('resume') &&
                      _isPdf)
                    OutlinedButton.icon(
                      onPressed: _busy || _bytes == null
                          ? null
                          : _editWithCanva,
                      icon: const Icon(Icons.design_services_outlined),
                      label: const Text('Edit in Canva'),
                    ),
                  if (_isPdf && widget.onReplacePdf == null)
                    OutlinedButton.icon(
                      onPressed: _busy || _bytes == null
                          ? null
                          : () async {
                              final bytes = _bytes;
                              if (bytes == null) return;
                              final opened =
                                  await ProfilePdfDownload.openForPrint(bytes);
                              if (!opened && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Use the PDF viewer print control or download the PDF to print.',
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Print PDF'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _bytes == null ? null : _download,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Download PDF'),
                  ),
                  if (widget.onReplacePdf != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: _green),
                      onPressed: _replacing ? null : _replace,
                      icon: _replacing
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.upload_file_outlined),
                      label: Text(
                        _replacing ? 'Saving...' : 'Upload revised PDF',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
