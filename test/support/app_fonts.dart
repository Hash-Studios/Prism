import 'package:flutter/services.dart';

/// Loads the app's own fonts, so a test measures text and icons as the app draws them. Call it in `setUpAll`.
Future<void> loadAppFontsForTest() async {
  const Map<String, String> fonts = <String, String>{
    'packages/prism_design/Google Sans Flex': 'packages/prism_design/fonts/GoogleSansFlex.ttf',
    'packages/prism_design/PrismIcons': 'packages/prism_design/fonts/PrismIcons.ttf',
    'Fraunces': 'assets/fonts/Fraunces-Variable.ttf',
    'JamIcons': 'assets/fonts/JamIcons.ttf',
  };
  for (final MapEntry<String, String>(key: String family, value: String asset) in fonts.entries) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}
