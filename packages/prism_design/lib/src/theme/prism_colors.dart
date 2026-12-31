import 'package:flutter/material.dart';

/// Hard-coded semantic color tokens for Prism UI chrome.
///
/// Prefer [Theme.of(context).colorScheme] for surface/content colors that
/// change with the active theme. Use [PrismColors] only for values that must
/// remain constant across all themes — e.g. brand accents and overlay helpers.
// ignore: avoid_classes_with_only_static_members
abstract final class PrismColors {
  /// Status: something went well (approved, saved, earned). Pair it with an icon or a label.
  static const Color success = Color(0xFF2FBF71);

  /// Status: needs attention (pending, streak at risk). Pair it with an icon or a label.
  static const Color warning = Color(0xFFFFB454);

  /// White for content over photography and scrims. Do not use it on theme surfaces such as `primaryColor`,
  /// which is white in Frost White. Use `onColor` from `contrast.dart` there.
  static const Color onPrimary = Colors.white;

  /// The dark layer between a picture and the [onPrimary] content on it. Use it with an alpha.
  static const Color imageScrim = Colors.black;

  /// Destructive red for light surfaces. Also the fill for destructive buttons that carry white text.
  static const Color destructiveLight = Color(0xFFD93036);

  /// Destructive red for dark surfaces.
  static const Color destructiveDark = Color(0xFFFF6369);

  /// Text and icon colour for destructive actions such as Delete Account. It does not follow the user accent.
  static Color destructive(Brightness brightness) => brightness == Brightness.dark ? destructiveDark : destructiveLight;
}

/// Icons one level below the main ones.
abstract final class PrismInk {
  /// Alpha of a secondary icon in the theme foreground colour, such as a row chevron or an external-link glyph.
  /// It keeps the icon at 3:1 or more against the page.
  static const double iconAlpha = 0.5;
}
