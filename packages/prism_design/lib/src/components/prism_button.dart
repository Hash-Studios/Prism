import 'package:flutter/material.dart';
import 'package:prism_design/src/components/prism_progress.dart';
import 'package:prism_design/src/foundation/press_scale.dart';
import 'package:prism_design/src/foundation/prism_haptics.dart';
import 'package:prism_design/src/theme/prism_text_styles.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// How much weight a [PrismButton] carries. Use one [primary] per screen.
enum PrismButtonVariant {
  /// The one main action. Filled with the accent.
  primary,

  /// A supporting action. Neutral fill.
  tonal,

  /// A low-weight action. Text only.
  ghost,

  /// Deletes or removes something. Filled with the error colour.
  danger,
}

enum PrismButtonSize {
  /// Full height. Page and sheet actions.
  large,

  /// Lower. Actions inside cards and rows.
  compact,
}

/// The app's button. It scales down while pressed and shows a spinner in place of its label while [loading].
class PrismButton extends StatelessWidget {
  const PrismButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = PrismButtonVariant.primary,
    this.size = PrismButtonSize.large,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = false,
    this.maxLines = 1,
    this.haptic = true,
  });

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final PrismButtonVariant variant;
  final PrismButtonSize size;
  final IconData? icon;

  /// A widget after the label, for example a coin icon next to a price.
  final Widget? trailing;

  /// Shows a spinner and blocks taps.
  final bool loading;

  /// Fills the available width.
  final bool expand;

  final int? maxLines;

  /// Disable when the action provides its own outcome feedback.
  final bool haptic;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool large = size == PrismButtonSize.large;
    final (Color bg, Color fg) = switch (variant) {
      PrismButtonVariant.primary => (cs.primary, cs.onPrimary),
      PrismButtonVariant.tonal => (cs.onSurface.withValues(alpha: PrismLook.controlAlpha), cs.onSurface),
      PrismButtonVariant.ghost => (Colors.transparent, cs.onSurface),
      PrismButtonVariant.danger => (cs.error, cs.onError),
    };
    final bool enabled = onPressed != null && !loading;
    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[Icon(icon, size: large ? 20 : 18), const SizedBox(width: PrismSpace.xs)],
        Flexible(
          // 28 points at the largest text sizes. Longer German labels do not fit a phone above that.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.75,
            child: Text(
              label,
              maxLines: maxLines,
              overflow: maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        if (trailing != null) ...<Widget>[const SizedBox(width: PrismSpace.xs), trailing!],
      ],
    );
    return PressScale(
      enabled: enabled,
      child: FilledButton(
        onPressed: loading
            ? () {}
            : onPressed == null
            ? null
            : () {
                if (haptic) PrismHaptics.tap();
                onPressed!();
              },
        style:
            FilledButton.styleFrom(
              backgroundColor: bg,
              foregroundColor: fg,
              disabledBackgroundColor: variant == PrismButtonVariant.ghost
                  ? Colors.transparent
                  : cs.onSurface.withValues(alpha: PrismLook.disabledAlpha),
              disabledForegroundColor: cs.onSurface.withValues(alpha: 0.5),
              minimumSize: Size(expand ? double.infinity : 0, large ? PrismSize.button : PrismSize.buttonCompact),
              padding: EdgeInsets.symmetric(horizontal: large ? PrismSpace.xl : PrismSpace.md),
              textStyle: large ? PrismTextStyles.button : PrismTextStyles.button.copyWith(fontSize: 15),
              splashFactory: NoSplash.splashFactory,
            ).copyWith(
              shape: loading ? const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()) : const _PressedShape(),
            ),
        child: loading ? PrismSpinner(size: large ? 20 : 16, color: fg) : content,
      ),
    );
  }
}

/// A pill that turns into a rounded square while it is held down.
class _PressedShape implements WidgetStateProperty<OutlinedBorder> {
  const _PressedShape();

  @override
  OutlinedBorder resolve(Set<WidgetState> states) => states.contains(WidgetState.pressed)
      ? const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(PrismRadius.pressed)))
      : const StadiumBorder();
}

/// A round icon button with a 44 point tap target. [tooltip] is required: it is also the screen reader label.
class PrismIconButton extends StatelessWidget {
  const PrismIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = true,
    this.onImage = false,
    this.glass = false,
    this.size = 44,
    this.iconSize = PrismSize.icon,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Draws a neutral circle behind the icon. Turn it off only inside a surface that is already a control.
  final bool filled;

  /// For buttons that sit on a wallpaper: a dark translucent circle and a white icon on every theme.
  final bool onImage;

  /// For header buttons over a cover that may be light or dark: a near-opaque page-colour circle with a soft shadow
  /// and an ink icon, readable on any image and in every theme.
  final bool glass;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color fg = color ?? (onImage && !glass ? Colors.white : cs.onSurface);
    final Color? bg = glass
        ? cs.surface.withValues(alpha: 0.92)
        : onImage
        ? Colors.black.withValues(alpha: 0.5)
        : filled
        ? cs.onSurface.withValues(alpha: PrismLook.controlAlpha)
        : null;
    final Widget button = IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: iconSize),
      color: fg,
      disabledColor: fg.withValues(alpha: 0.38),
      style: IconButton.styleFrom(
        backgroundColor: bg,
        minimumSize: Size.square(size),
        fixedSize: Size.square(size),
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
      ),
    );
    return PressScale(
      enabled: onPressed != null,
      // The shadow sits under the circle, not the button: on Android the button pads its tap target to 48.
      child: glass
          ? Stack(
              alignment: Alignment.center,
              children: <Widget>[
                SizedBox.square(
                  dimension: size,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 1))],
                    ),
                  ),
                ),
                button,
              ],
            )
          : button,
    );
  }
}
