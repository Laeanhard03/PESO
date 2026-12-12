import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'peso_theme.dart';

/// Shared, presentation-only building blocks for the JobKonek redesign.
///
/// None of these widgets fetch or mutate data: screens pass real values and
/// callbacks in, so existing state management and API calls stay untouched.

/// Semantic color role for chips, tiles and icons.
enum PesoTone { brand, success, info, warning, danger, neutral, gold }

/// Resolved foreground/background pair for a [PesoTone] in the current theme.
class PesoToneColors {
  const PesoToneColors(this.foreground, this.background);

  final Color foreground;
  final Color background;

  static PesoToneColors of(BuildContext context, PesoTone tone) {
    final dark = context.isPesoDark;
    switch (tone) {
      case PesoTone.brand:
      case PesoTone.success:
        return dark
            ? const PesoToneColors(Color(0xFF7BE0A6), Color(0xFF123A26))
            : const PesoToneColors(
                PesoTokens.brandGreen,
                PesoTokens.brandGreenLight,
              );
      // Teal rather than blue: the redesign retires the old blue palette.
      case PesoTone.info:
        return dark
            ? const PesoToneColors(Color(0xFF8FD3E8), Color(0xFF113340))
            : const PesoToneColors(Color(0xFF1F6F8B), Color(0xFFE2F1F6));
      case PesoTone.warning:
        return dark
            ? const PesoToneColors(Color(0xFFF7C86B), Color(0xFF3A2C0E))
            : const PesoToneColors(Color(0xFF92400E), Color(0xFFFEF3C7));
      case PesoTone.danger:
        return dark
            ? const PesoToneColors(Color(0xFFFCA5A5), Color(0xFF3F1515))
            : const PesoToneColors(Color(0xFFB91C1C), Color(0xFFFEE2E2));
      case PesoTone.gold:
        return dark
            ? const PesoToneColors(PesoTokens.accentGold, Color(0xFF3A2E14))
            : const PesoToneColors(
                PesoTokens.accentGoldText,
                PesoTokens.accentGoldSoft,
              );
      case PesoTone.neutral:
        return PesoToneColors(
          context.pesoTextSecondary,
          dark ? PesoTheme.darkRaisedSurface : const Color(0xFFEFF3F1),
        );
    }
  }
}

/// Compact pill for statuses ("Under Process", "84% match", "Open").
class PesoStatusChip extends StatelessWidget {
  const PesoStatusChip({
    super.key,
    required this.label,
    this.tone = PesoTone.neutral,
    this.icon,
    this.dense = false,
  });

  final String label;
  final PesoTone tone;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = PesoToneColors.of(context, tone);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 12 : 14, color: colors.foreground),
            SizedBox(width: dense ? 4 : 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.foreground,
                fontSize: dense ? 11 : 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Section title with optional supporting line and trailing action.
class PesoSectionHeader extends StatelessWidget {
  const PesoSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          PesoIconBadge(icon: icon!, size: 40),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  height: 1.3,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    color: context.pesoTextSecondary,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

/// Rounded-square icon container used in list rows, tiles and headers.
class PesoIconBadge extends StatelessWidget {
  const PesoIconBadge({
    super.key,
    required this.icon,
    this.tone = PesoTone.brand,
    this.size = 44,
  });

  final IconData icon;
  final PesoTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = PesoToneColors.of(context, tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, size: size * 0.48, color: colors.foreground),
    );
  }
}

/// Bordered content card that follows light/dark theme and supports taps.
class PesoCard extends StatelessWidget {
  const PesoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.highlighted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Draws a brand-colored border, e.g. for the selected or top-match card.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(PesoTokens.radiusLG);
    return Material(
      color: context.pesoSurface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: highlighted ? context.pesoAccent : context.pesoBorder,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A number + label tile. Labels wrap instead of being cut off.
class PesoStatTile extends StatelessWidget {
  const PesoStatTile({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.tone = PesoTone.brand,
    this.onTap,
  });

  final String value;
  final String label;
  final IconData icon;
  final PesoTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PesoCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          PesoIconBadge(icon: icon, tone: tone, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: TextStyle(
                      color: context.pesoTextPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    color: context.pesoTextSecondary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(
              Icons.chevron_right_rounded,
              color: context.pesoTextMuted,
              size: 20,
            ),
        ],
      ),
    );
  }
}

/// Friendly placeholder when a list has no real records yet.
class PesoEmptyState extends StatelessWidget {
  const PesoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PesoIconBadge(icon: icon, tone: PesoTone.neutral, size: 56),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.pesoTextSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Error placeholder with a real retry callback (never a decorative button).
class PesoErrorState extends StatelessWidget {
  const PesoErrorState({
    super.key,
    required this.message,
    this.title = 'Something went wrong',
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PesoIconBadge(
                icon: Icons.cloud_off_rounded,
                tone: PesoTone.danger,
                size: 56,
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.pesoTextPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.pesoTextSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading placeholder block. Pulses gently unless reduced motion is on.
class PesoSkeleton extends StatefulWidget {
  const PesoSkeleton({
    super.key,
    this.width = double.infinity,
    this.height = 14,
    this.radius = 8,
  });

  final double width;
  final double height;
  final double radius;

  @override
  State<PesoSkeleton> createState() => _PesoSkeletonState();
}

class _PesoSkeletonState extends State<PesoSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = context.isPesoDark
        ? PesoTheme.darkRaisedSurface
        : const Color(0xFFE9EEEB);
    return FadeTransition(
      opacity: Tween<double>(begin: 0.55, end: 1).animate(_controller),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Type scale: the single place screens take their text styles from.
// ---------------------------------------------------------------------------

/// JobKonek type scale (Inter): page title, section title, body, caption.
/// Nothing in the app should go below [caption] (12.5px).
abstract final class PesoType {
  static TextStyle pageTitle(BuildContext context, {bool compact = false}) =>
      TextStyle(
        color: context.pesoTextPrimary,
        fontSize: compact ? 24 : 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.2,
      );

  static TextStyle sectionTitle(BuildContext context) => TextStyle(
    color: context.pesoTextPrimary,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.3,
  );

  static TextStyle body(BuildContext context) =>
      TextStyle(color: context.pesoTextSecondary, fontSize: 15, height: 1.55);

  static TextStyle label(BuildContext context) => TextStyle(
    color: context.pesoTextPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  static TextStyle caption(BuildContext context) =>
      TextStyle(color: context.pesoTextMuted, fontSize: 12.5, height: 1.45);
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

enum PesoButtonVariant { primary, secondary, text, danger }

/// One button component for the whole app.
///
/// * primary: filled brand green, the one main action on a screen.
/// * secondary: outlined, for the alternative action.
/// * text: low-emphasis links such as "Forgot password?".
/// * danger: destructive actions.
///
/// While [loading] the button keeps its colour (busy, not disabled), shows a
/// spinner and ignores taps. Hover and pressed overlays come from Material.
class PesoButton extends StatelessWidget {
  const PesoButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = PesoButtonVariant.primary,
    this.loading = false,
    this.expand = false,
    this.large = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final PesoButtonVariant variant;
  final bool loading;

  /// Stretch to the full available width.
  final bool expand;

  /// 52px tall instead of 48px, for the main action of a form.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final accent = context.pesoAccent;
    final danger = PesoToneColors.of(context, PesoTone.danger).foreground;
    final filledColor = variant == PesoButtonVariant.danger ? danger : accent;
    final minimumSize = Size(expand ? double.infinity : 48, large ? 52 : 48);
    final textStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: large ? 15.5 : 14.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
    );
    final callback = loading ? null : onPressed;

    Widget content(Color spinnerColor) {
      if (loading) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: spinnerColor,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        );
      }
      if (icon == null) return Text(label, textAlign: TextAlign.center);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      );
    }

    switch (variant) {
      case PesoButtonVariant.primary:
      case PesoButtonVariant.danger:
        return FilledButton(
          onPressed: callback,
          style: FilledButton.styleFrom(
            backgroundColor: filledColor,
            foregroundColor: PesoTokens.textOnGreen,
            disabledBackgroundColor: loading ? filledColor : context.pesoBorder,
            disabledForegroundColor: loading
                ? PesoTokens.textOnGreen
                : context.pesoTextMuted,
            minimumSize: minimumSize,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            shape: shape,
            textStyle: textStyle,
            elevation: 0,
          ),
          child: content(PesoTokens.textOnGreen),
        );
      case PesoButtonVariant.secondary:
        return OutlinedButton(
          onPressed: callback,
          style: OutlinedButton.styleFrom(
            foregroundColor: context.pesoTextPrimary,
            backgroundColor: context.pesoSurface,
            disabledForegroundColor: context.pesoTextMuted,
            side: BorderSide(color: context.pesoBorder, width: 1.2),
            minimumSize: minimumSize,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape: shape,
            textStyle: textStyle,
          ),
          child: content(accent),
        );
      case PesoButtonVariant.text:
        return TextButton(
          onPressed: callback,
          style: TextButton.styleFrom(
            foregroundColor: context.pesoLink,
            disabledForegroundColor: context.pesoTextMuted,
            minimumSize: Size(expand ? double.infinity : 48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: shape,
            textStyle: textStyle,
          ),
          child: content(context.pesoLink),
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Status badge
// ---------------------------------------------------------------------------

/// Status pill that always pairs colour with an icon, so a status is never
/// shown by colour alone. Pass [icon] to override the default for the tone.
class PesoStatusBadge extends StatelessWidget {
  const PesoStatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final PesoTone tone;
  final IconData? icon;

  static IconData defaultIcon(PesoTone tone) => switch (tone) {
    PesoTone.success || PesoTone.brand => Icons.check_circle_rounded,
    PesoTone.info => Icons.hourglass_top_rounded,
    PesoTone.warning => Icons.error_outline_rounded,
    PesoTone.danger => Icons.cancel_rounded,
    PesoTone.gold => Icons.schedule_rounded,
    PesoTone.neutral => Icons.radio_button_unchecked_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = PesoToneColors.of(context, tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? defaultIcon(tone), size: 15, color: colors.foreground),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.foreground,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notice banner
// ---------------------------------------------------------------------------

/// Inline notice for guidance, warnings and errors inside a card or form.
class PesoNotice extends StatelessWidget {
  const PesoNotice({
    super.key,
    required this.message,
    this.tone = PesoTone.info,
    this.title,
    this.icon,
  });

  final String message;
  final String? title;
  final PesoTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = PesoToneColors.of(context, tone);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? PesoStatusBadge.defaultIcon(tone),
            size: 20,
            color: colors.foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      color: colors.foreground,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Form inputs
// ---------------------------------------------------------------------------

/// Shared text-field decoration: a floating label that stays visible while
/// typing, optional helper text, and inline error text in the danger colour.
InputDecoration pesoInputDecoration(
  BuildContext context, {
  required String label,
  IconData? icon,
  String? hintText,
  String? helperText,
  String? errorText,
  Widget? suffixIcon,
}) {
  final radius = BorderRadius.circular(PesoTokens.radiusMD);
  final danger = PesoToneColors.of(context, PesoTone.danger).foreground;
  OutlineInputBorder outline(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hintText,
    helperText: helperText,
    helperMaxLines: 3,
    errorText: errorText,
    errorMaxLines: 3,
    prefixIcon: icon == null ? null : Icon(icon, size: 21),
    prefixIconColor: context.pesoTextMuted,
    suffixIconColor: context.pesoTextMuted,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: context.pesoInputSurface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    labelStyle: TextStyle(color: context.pesoTextMuted, fontSize: 15),
    floatingLabelStyle: TextStyle(
      color: context.pesoLink,
      fontWeight: FontWeight.w600,
    ),
    hintStyle: TextStyle(color: context.pesoTextMuted, fontSize: 14.5),
    helperStyle: PesoType.caption(context),
    errorStyle: TextStyle(color: danger, fontSize: 12.5, height: 1.35),
    border: outline(context.pesoBorder),
    enabledBorder: outline(context.pesoBorder),
    disabledBorder: outline(context.pesoBorder),
    focusedBorder: outline(context.pesoAccent, 2),
    errorBorder: outline(danger),
    focusedErrorBorder: outline(danger, 2),
  );
}

/// "or" divider between a form's main action and its alternative.
class PesoOrDivider extends StatelessWidget {
  const PesoOrDivider({super.key, this.label = 'or'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Divider(color: context.pesoBorder));
    return Row(
      children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(label, style: PesoType.caption(context)),
        ),
        line,
      ],
    );
  }
}

/// Full-width "Continue with Google" button used by sign-in and registration.
/// Only the look lives here; callers keep their own Google sign-in logic.
class PesoGoogleButton extends StatelessWidget {
  const PesoGoogleButton({
    super.key,
    required this.onPressed,
    this.label = 'Continue with Google',
  });

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: context.pesoTextPrimary,
          backgroundColor: context.pesoSurface,
          disabledForegroundColor: context.pesoTextMuted,
          side: BorderSide(color: context.pesoBorder, width: 1.2),
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PesoTokens.radiusMD),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Row(
          key: const ValueKey<String>('google-sign-in-content'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.g_mobiledata_rounded, size: 30),
            const SizedBox(width: 6),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }
}
