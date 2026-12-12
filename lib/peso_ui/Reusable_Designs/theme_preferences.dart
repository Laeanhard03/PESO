import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'design_tokens.dart';
import 'peso_components.dart';
import 'peso_theme.dart';

/// Remembers the visitor's Light / Dark / System choice on this device.
///
/// The saved mode is restored before the first frame. The landing page asks
/// only when this device has no saved choice.
abstract final class ThemePreferences {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'peso.theme-mode.v1';
  static const Duration _readTimeout = Duration(milliseconds: 800);
  static const Duration _writeTimeout = Duration(milliseconds: 800);

  static String? _sessionValue;

  static ThemeMode? _parse(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => null,
  };

  static Future<String?> _read() async {
    try {
      return await _storage.read(key: _key).timeout(_readTimeout);
    } catch (_) {
      return null;
    }
  }

  /// Applies a saved choice before the first frame to avoid a theme flash.
  static Future<void> restore() async {
    final stored = await _read();
    final mode = _parse(stored);
    if (mode == null) return;
    _sessionValue = stored;
    PesoTheme.setMode(mode);
  }

  /// Whether this device already has a valid theme choice saved.
  ///
  /// Retry storage here in case the early startup read timed out.
  static Future<bool> hasSavedChoice() async {
    if (_parse(_sessionValue) != null) return true;
    final stored = await _read();
    if (_parse(stored) == null) return false;
    _sessionValue = stored;
    return true;
  }

  /// Applies and remembers [mode]. Dismissing the prompt saves `system`.
  static Future<void> save(ThemeMode mode) async {
    _sessionValue = mode.name;
    PesoTheme.setMode(mode);
    try {
      await _storage.write(key: _key, value: mode.name).timeout(_writeTimeout);
    } catch (_) {
      // The in-memory value still prevents a second prompt this session.
    }
  }

  /// The account profile only stores dark on/off. A device that chose
  /// "Use system setting" keeps following the device instead.
  static void applyProfileDarkMode(bool darkMode) {
    if (_sessionValue == ThemeMode.system.name) return;
    PesoTheme.setMode(darkMode ? ThemeMode.dark : ThemeMode.light);
  }
}

/// Small page-load dialog. A Material dialog already provides the focus
/// trap, focus return, Esc and click-outside dismissal.
abstract final class ThemeChoicePrompt {
  static Future<void> showOnPageLoad(BuildContext context) async {
    if (!context.mounted || await ThemePreferences.hasSavedChoice()) return;
    if (!context.mounted) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final choice = await showGeneralDialog<ThemeMode>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close theme choice',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, _, _) => const _ThemeChoiceDialog(),
      transitionBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    );
    // Choosing, closing, Esc and clicking outside all count as handled.
    await ThemePreferences.save(choice ?? ThemeMode.system);
  }
}

class _ThemeChoiceDialog extends StatelessWidget {
  const _ThemeChoiceDialog();

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 480;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            key: const Key('theme-choice-prompt'),
            color: context.pesoSurface,
            borderRadius: BorderRadius.circular(PesoTokens.radiusLG),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: 'Choose how JobKonek looks',
              child: Padding(
                padding: EdgeInsets.fromLTRB(compact ? 20 : 24, 12, 12, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              'How should JobKonek look?',
                              style: PesoType.sectionTitle(context),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('theme-choice-close'),
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: context.pesoTextMuted,
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text(
                        'You can change this later in Settings.',
                        style: PesoType.body(context),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PesoButton(
                            key: const Key('theme-choice-light'),
                            label: 'Light',
                            icon: Icons.light_mode_outlined,
                            variant: PesoButtonVariant.secondary,
                            expand: true,
                            onPressed: () =>
                                Navigator.of(context).pop(ThemeMode.light),
                          ),
                          const SizedBox(height: 8),
                          PesoButton(
                            key: const Key('theme-choice-dark'),
                            label: 'Dark',
                            icon: Icons.dark_mode_outlined,
                            variant: PesoButtonVariant.secondary,
                            expand: true,
                            onPressed: () =>
                                Navigator.of(context).pop(ThemeMode.dark),
                          ),
                          const SizedBox(height: 8),
                          PesoButton(
                            key: const Key('theme-choice-system'),
                            label: 'Use system setting',
                            icon: Icons.settings_suggest_outlined,
                            variant: PesoButtonVariant.text,
                            expand: true,
                            onPressed: () =>
                                Navigator.of(context).pop(ThemeMode.system),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
