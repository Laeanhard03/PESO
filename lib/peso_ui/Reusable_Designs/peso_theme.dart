import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Cached, native Material styling: no font downloads or animation packages.
abstract final class PesoTheme {
  static const Color darkPageBackground = Color(0xFF07140F);
  static const Color darkSurface = Color(0xFF0D2119);
  static const Color darkRaisedSurface = Color(0xFF10251B);
  static const Color darkInputSurface = Color(0xFF0A1C14);
  static const Color darkBorder = Color(0xFF1E4933);
  static const Color darkAccent = Color(0xFF148542);
  static const Color darkAccentSoft = Color(0xFF153A28);

  /// Readable green for links and labels on dark surfaces (darkAccent is
  /// too dark for small text there).
  static const Color darkLink = Color(0xFF7BE0A6);
  static const Color darkText = Color(0xFFE7F3EC);
  static const Color darkTextSecondary = Color(0xFFA8C0B1);
  static const Color darkTextMuted = Color(0xFF81998B);

  /// Follows the device (prefers-color-scheme) until the user chooses.
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(
    ThemeMode.system,
  );
  static final ThemeData light = _build();
  static final ThemeData dark = _buildDark();

  static void toggleMode() {
    setMode(
      themeMode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  static void setMode(ThemeMode mode) {
    themeMode.value = mode;
  }

  static ThemeData _build() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: PesoTokens.brandGreen,
          brightness: Brightness.light,
        ).copyWith(
          primary: PesoTokens.brandGreen,
          onPrimary: Colors.white,
          secondary: PesoTokens.accentGoldText,
          tertiary: PesoTokens.infoBlue,
          surface: Colors.white,
          onSurface: PesoTokens.textPrimary,
          onSurfaceVariant: PesoTokens.textSecondary,
          outline: const Color(0xFF7A8B83),
          outlineVariant: PesoTokens.borderSubtle,
        );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: PesoTokens.fontFamily,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PesoTokens.radiusInput),
    );
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: PesoTokens.borderSubtle),
    );
    return base.copyWith(
      scaffoldBackgroundColor: PesoTokens.surfaceNeutral,
      dividerColor: PesoTokens.borderSubtle,
      textTheme: base.textTheme
          .copyWith(
            headlineLarge: PesoTokens.headlineLarge,
            headlineMedium: PesoTokens.headlineMedium,
            headlineSmall: PesoTokens.headlineSmall,
            titleLarge: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: PesoTokens.textPrimary,
            ),
            bodyLarge: PesoTokens.bodyMedium,
            bodyMedium: PesoTokens.bodySmall.copyWith(
              color: PesoTokens.textPrimary,
            ),
            bodySmall: PesoTokens.bodySmall.copyWith(fontSize: 12),
            labelLarge: PesoTokens.labelLarge,
          )
          .apply(fontFamily: PesoTokens.fontFamily),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Colors.white,
        selectedColor: PesoTokens.brandGreenLight,
        side: const BorderSide(color: PesoTokens.borderSubtle),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: PesoTokens.labelLarge,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: PesoTokens.brandGreenLight,
        elevation: 0,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: PesoTokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: PesoTokens.borderSubtle),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PesoTokens.surfaceNeutral,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: PesoTokens.brandGreen, width: 2),
        ),
        errorBorder: border.copyWith(
          borderSide: const BorderSide(color: PesoTokens.errorRed),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: const BorderSide(color: PesoTokens.errorRed, width: 2),
        ),
        hintStyle: const TextStyle(color: PesoTokens.textMuted, fontSize: 14),
        floatingLabelStyle: const TextStyle(
          color: PesoTokens.brandGreen,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: PesoTokens.labelLarge,
          elevation: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: PesoTokens.brandGreen,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: PesoTokens.labelLarge,
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
          side: const BorderSide(color: PesoTokens.borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: PesoTokens.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
          textStyle: PesoTokens.labelLarge,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: PesoTokens.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: shape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.white,
        contentTextStyle: const TextStyle(
          color: PesoTokens.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: PesoTokens.borderSubtle),
        ),
        showCloseIcon: true,
        closeIconColor: PesoTokens.textSecondary,
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: PesoTokens.brandGreen,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(
          PesoTokens.brandGreenPale,
        ),
        headingTextStyle: PesoTokens.labelLarge,
        dataTextStyle: PesoTokens.bodySmall.copyWith(
          color: PesoTokens.textPrimary,
        ),
        dividerThickness: 0.5,
      ),
    );
  }

  static ThemeData _buildDark() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: PesoTokens.brandGreen,
          brightness: Brightness.dark,
        ).copyWith(
          primary: darkAccent,
          onPrimary: Colors.white,
          secondary: const Color(0xFFF2C768),
          tertiary: const Color(0xFF8FB8FF),
          surface: darkPageBackground,
          onSurface: darkText,
          onSurfaceVariant: darkTextSecondary,
          outline: darkTextMuted,
          outlineVariant: darkBorder,
          surfaceContainerLowest: darkPageBackground,
          surfaceContainerLow: darkSurface,
          surfaceContainer: darkSurface,
          surfaceContainerHigh: darkRaisedSurface,
          surfaceContainerHighest: darkRaisedSurface,
        );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: PesoTokens.fontFamily,
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(PesoTokens.radiusInput)),
    );
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: darkBorder),
    );

    return base.copyWith(
      scaffoldBackgroundColor: darkPageBackground,
      canvasColor: darkPageBackground,
      dividerColor: darkBorder,
      textTheme: base.textTheme
          .copyWith(
            headlineLarge: PesoTokens.headlineLarge.copyWith(color: darkText),
            headlineMedium: PesoTokens.headlineMedium.copyWith(color: darkText),
            headlineSmall: PesoTokens.headlineSmall.copyWith(color: darkText),
            titleLarge: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: darkText,
            ),
            bodyLarge: PesoTokens.bodyMedium.copyWith(color: darkText),
            bodyMedium: PesoTokens.bodySmall.copyWith(color: darkText),
            bodySmall: PesoTokens.bodySmall.copyWith(color: darkTextSecondary),
            labelLarge: PesoTokens.labelLarge.copyWith(color: darkText),
          )
          .apply(fontFamily: PesoTokens.fontFamily),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: darkSurface,
        selectedColor: darkAccentSoft,
        side: const BorderSide(color: darkBorder),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PesoTokens.radiusInput),
        ),
        labelStyle: PesoTokens.labelLarge.copyWith(color: darkText),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: darkPageBackground,
        indicatorColor: darkAccentSoft,
        elevation: 0,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: darkPageBackground,
        foregroundColor: darkText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkInputSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: darkAccent, width: 2),
        ),
        errorBorder: border.copyWith(
          borderSide: const BorderSide(color: PesoTokens.errorRed),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: const BorderSide(color: PesoTokens.errorRed, width: 2),
        ),
        hintStyle: const TextStyle(color: darkTextMuted, fontSize: 14),
        floatingLabelStyle: const TextStyle(
          color: darkAccent,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          backgroundColor: darkAccent,
          foregroundColor: Colors.white,
          textStyle: PesoTokens.labelLarge.copyWith(color: Colors.white),
          elevation: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: darkAccent,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: PesoTokens.labelLarge.copyWith(color: Colors.white),
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          minimumSize: const Size(48, 48),
          shape: shape,
          side: const BorderSide(color: darkBorder),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: PesoTokens.labelLarge.copyWith(color: darkText),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: darkAccent,
          minimumSize: const Size(48, 48),
          shape: shape,
          textStyle: PesoTokens.labelLarge.copyWith(color: darkAccent),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: shape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: darkSurface,
        contentTextStyle: const TextStyle(
          color: darkText,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkBorder),
        ),
        showCloseIcon: true,
        closeIconColor: darkTextSecondary,
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: darkAccent,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(darkSurface),
        headingTextStyle: PesoTokens.labelLarge.copyWith(color: darkText),
        dataTextStyle: PesoTokens.bodySmall.copyWith(color: darkText),
        dividerThickness: 0.5,
      ),
    );
  }
}

extension PesoThemeContext on BuildContext {
  bool get isPesoDark => Theme.of(this).brightness == Brightness.dark;

  Color get pesoPageSurface =>
      isPesoDark ? PesoTheme.darkPageBackground : PesoTokens.surfaceNeutral;

  Color get pesoSurface => isPesoDark ? PesoTheme.darkSurface : Colors.white;

  Color get pesoRaisedSurface =>
      isPesoDark ? PesoTheme.darkRaisedSurface : Colors.white;

  Color get pesoInputSurface =>
      isPesoDark ? PesoTheme.darkInputSurface : PesoTokens.surfaceNeutral;

  Color get pesoBorder =>
      isPesoDark ? PesoTheme.darkBorder : PesoTokens.borderSubtle;

  Color get pesoTextPrimary =>
      isPesoDark ? PesoTheme.darkText : PesoTokens.textPrimary;

  Color get pesoTextSecondary =>
      isPesoDark ? PesoTheme.darkTextSecondary : PesoTokens.textSecondary;

  Color get pesoTextMuted =>
      isPesoDark ? PesoTheme.darkTextMuted : PesoTokens.textMuted;

  Color get pesoSoftGreen =>
      isPesoDark ? PesoTheme.darkAccentSoft : PesoTokens.brandGreenLight;

  Color get pesoAccent =>
      isPesoDark ? PesoTheme.darkAccent : PesoTokens.brandGreen;

  /// Green for text-only actions and floating labels, readable in both modes.
  Color get pesoLink => isPesoDark ? PesoTheme.darkLink : PesoTokens.brandGreen;
}
