import 'package:flutter/material.dart';
import 'package:prism_design/src/theme/prism_colors.dart';
import 'package:prism_design/src/tokens/tokens.g.dart';

/// Font family names.
abstract final class PrismFonts {
  /// The font of every text in the app.
  static const String sans = PrismLook.textFamily;

  /// The font of the "prism" wordmark only.
  static const String fraunces = 'Fraunces';

  /// The font of the Android lock screen clock in wallpaper previews.
  static const String roboto = 'Roboto';
}

/// The text styles of the app. The numbers come from `design/tokens.json`. Text is `onSurface`, and [body], [caption] and
/// [eyebrow] are the secondary colour.
// ignore: avoid_classes_with_only_static_members
abstract final class PrismTextStyles {
  static TextStyle _ink(BuildContext context, TextStyle style) => style.copyWith(
    color: Theme.of(context).colorScheme.onSurface,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  static TextStyle _soft(BuildContext context, TextStyle style) =>
      _ink(context, style).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  /// Hero line for onboarding, paywalls and big moments. One per screen at most.
  static TextStyle display(BuildContext context) => _ink(context, PrismType.display);

  /// Button label. The button sets the colour.
  static const TextStyle button = PrismType.button;

  /// Page title.
  static TextStyle screenTitle(BuildContext context) => _ink(context, PrismType.screenTitle);

  /// Section heading.
  static TextStyle sectionTitle(BuildContext context) => _ink(context, PrismType.sectionTitle);

  /// Sheet headline.
  static TextStyle sheetHeadline(BuildContext context) => _ink(context, PrismType.sheetTitle);

  /// Card heading.
  static TextStyle cardTitle(BuildContext context) => _ink(context, PrismType.cardTitle);

  /// Row and tile title.
  static TextStyle rowTitle(BuildContext context) => _ink(context, PrismType.rowTitle);

  /// Sentences.
  static TextStyle body(BuildContext context) => _soft(context, PrismType.body);

  /// Small supporting text.
  static TextStyle caption(BuildContext context) => _soft(context, PrismType.caption);

  /// Small label above a value, in sentence case. Once per screen at most.
  static TextStyle eyebrow(BuildContext context) => _soft(context, PrismType.eyebrow);

  /// Big number: coins, streaks, counts. The letter spacing follows [size].
  static TextStyle numeral(BuildContext context, [double? size]) {
    final TextStyle style = _ink(context, PrismType.numeral);
    if (size == null) return style;
    return style.copyWith(fontSize: size, letterSpacing: style.letterSpacing! * size / style.fontSize!);
  }

  /// The "prism" wordmark in the top bar. Fraunces with its WONK axis on.
  static const TextStyle brandName = TextStyle(
    fontFamily: PrismFonts.fraunces,
    fontWeight: FontWeight.bold,
    fontSize: 14,
    color: PrismColors.onPrimary,
    fontVariations: <FontVariation>[FontVariation('WONK', 1)],
  );
}
