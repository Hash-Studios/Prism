import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/l10n/l10n.dart';

extension SetupPlatformLabel on SetupPlatform {
  String label(AppLocalizations l10n) =>
      this == SetupPlatform.ios ? l10n.setupsPlatformIphone : l10n.setupsPlatformAndroid;
}

extension SetupStyleLabel on SetupStyle {
  String label(AppLocalizations l10n) => switch (this) {
    SetupStyle.minimal => l10n.setupsStyleMinimal,
    SetupStyle.dark => l10n.setupsStyleDark,
    SetupStyle.soft => l10n.setupsStyleSoft,
    SetupStyle.colourful => l10n.setupsStyleColourful,
    SetupStyle.textOnly => l10n.setupsStyleTextOnly,
    SetupStyle.widgets => l10n.setupsStyleWidgets,
  };
}

/// An icon look in the user's language when it is one the phone has. The name of an icon pack stays as it is.
String iconLookLabel(SetupPart icons, AppLocalizations l10n) {
  if (!icons.builtIn) return icons.name;
  return switch (icons.name) {
    'Default' => l10n.setupsIconsDefault,
    'Dark' => l10n.setupsIconsDark,
    'Clear' => l10n.setupsIconsClear,
    'Tinted' => l10n.setupsIconsTinted,
    'Shortcuts icons' => l10n.setupsIconsShortcuts,
    'Themed icons' => l10n.setupsIconsThemed,
    'No icons' => l10n.setupsIconsNone,
    _ => icons.name,
  };
}

String setupWallpaperLabel(SetupWallpaper wallpaper, AppLocalizations l10n) => switch (wallpaper) {
  PrismSetupWallpaper(:final String title) => title.isEmpty ? l10n.setupsWallOnPrism : title,
  OtherSetupWallpaper(:final String title) => title.isEmpty ? l10n.setupsWallOther : title,
};
