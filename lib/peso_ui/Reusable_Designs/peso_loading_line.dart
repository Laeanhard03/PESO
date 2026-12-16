import 'package:flutter/material.dart';

import 'peso_theme.dart';

/// A blocking card with a moving loading line, shown while the app saves or
/// checks something, so the job seeker can see that it is really working.
/// Call [close] when done (safe to call more than once).
class PesoLoadingLine {
  PesoLoadingLine._(this._entry, this._setMessage);

  final OverlayEntry? _entry;
  final void Function(String)? _setMessage;

  void updateMessage(String message) {
    if (!_closed) _setMessage?.call(message);
  }
  bool _closed = false;

  static PesoLoadingLine show(
    BuildContext context, {
    required String title,
    String message = '',
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return PesoLoadingLine._(null, null);
    var currentMessage = message;
    final entry = OverlayEntry(
      builder: (_) => PesoLoadingLineCard(title: title, message: currentMessage),
    );
    overlay.insert(entry);
    return PesoLoadingLine._(entry, (next) {
      currentMessage = next;
      entry.markNeedsBuild();
    });
  }

  void close() {
    if (_closed) return;
    _closed = true;
    // Remove even if the operation completes before the first overlay frame.
    _entry?.remove();
    _entry?.dispose();
  }
}

class PesoLoadingLineCard extends StatelessWidget {
  const PesoLoadingLineCard({
    super.key,
    required this.title,
    this.message = '',
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: ModalBarrier(color: Color(0x8C000000), dismissible: false),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Material(
                key: const Key('peso-loading-line'),
                color: context.pesoSurface,
                elevation: 16,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: context.pesoTextPrimary,
                        ),
                      ),
                      if (message.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          message,
                          style: TextStyle(
                            height: 1.4,
                            color: context.pesoTextSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          color: context.pesoAccent,
                          backgroundColor: context.pesoBorder,
                          semanticsLabel: title,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
