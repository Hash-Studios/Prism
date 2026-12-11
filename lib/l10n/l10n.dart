import 'package:Prism/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

export 'package:Prism/l10n/generated/app_localizations.dart';

/// Provides the generated messages for the active app locale.
extension AppLocalizationsBuildContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Messages for [context], or the device locale when [context] is above the app's [Localizations] widget.
///
/// [AppLocalizations.of] throws in that case. Callers that can run before the widget is under
/// [MaterialApp], such as the auto-rotate session listener, use this instead.
Future<AppLocalizations> localizationsFor(BuildContext context) {
  final AppLocalizations? inherited = Localizations.of<AppLocalizations>(context, AppLocalizations);
  if (inherited != null) return Future<AppLocalizations>.value(inherited);
  return loadDeviceAppLocalizations();
}

const int _maxDecimalFormatCacheEntries = 32;
final Map<String, NumberFormat> _decimalFormatCache = <String, NumberFormat>{};

NumberFormat _decimalFormatFor(String localeName) {
  final NumberFormat? cached = _decimalFormatCache[localeName];
  if (cached != null) return cached;
  if (_decimalFormatCache.length >= _maxDecimalFormatCacheEntries) {
    _decimalFormatCache.remove(_decimalFormatCache.keys.first);
  }
  final NumberFormat created = NumberFormat.decimalPattern(localeName);
  _decimalFormatCache[localeName] = created;
  return created;
}

/// Formats a whole number with the grouping and digits used by the active app locale.
String formatLocalizedNumber(int value, AppLocalizations l10n) => _decimalFormatFor(l10n.localeName).format(value);

/// Loads messages for an explicit locale in code that has no [BuildContext].
///
/// The locale resolves with Flutter's supported-locale rules. This does not
/// create a process-wide default locale.
Future<AppLocalizations> loadAppLocalizations(Locale locale) {
  final Locale resolvedLocale = basicLocaleListResolution(<Locale>[locale], AppLocalizations.supportedLocales);
  return AppLocalizations.delegate.load(resolvedLocale);
}

/// Loads messages for the device's preferred locale list using Flutter's locale resolution rules.
Future<AppLocalizations> loadDeviceAppLocalizations() {
  final Locale resolvedLocale = basicLocaleListResolution(
    WidgetsBinding.instance.platformDispatcher.locales,
    AppLocalizations.supportedLocales,
  );
  return loadAppLocalizations(resolvedLocale);
}
