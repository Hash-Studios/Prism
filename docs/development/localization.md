# Add a language to Prism

Prism uses Flutter `gen-l10n`. `lib/l10n/app_en.arb` is the English template. English is the fallback: keep `en` in `preferred-supported-locales` in `l10n.yaml`.

## Steps

1. Copy `lib/l10n/app_en.arb` to `lib/l10n/app_<locale>.arb` and set `@@locale`. Add the plural cases the language needs.
2. Run `fvm flutter gen-l10n`. Commit the catalog and the generated files in `lib/l10n/generated/` together. No manual locale list is needed.
3. Add Android translations in `android/app/src/main/res/values-<locale>/strings.xml`, including notification, widget and Quick Settings text. Dart localization may not be available there.
4. Add iOS translations: permission descriptions, App Shortcuts and background notifications. Register the locale in the Xcode project.
5. Follow the notification resource steps in [Notifications](../features/notifications.md). Background push banners use native resources because Dart may not be running.
6. Run `make l10n-check` and `make ci`. Drive the app in the new language on the iOS Simulator and Android emulator. Check long labels, dialogs, accessibility announcements, plurals, dates, numbers and text direction.

Do not ship machine-generated or placeholder translations as a supported locale.

## Change app copy

- Use `context.l10n` in widgets. Pass an `AppLocalizations` to helpers without a widget context. For device-local background work use `loadDeviceAppLocalizations()`. Use `loadAppLocalizations(locale)` when the caller supplies a locale.
- Keep whole sentences in ARB messages. Do not join translated fragments or derive labels by capitalizing stored identifiers.
- Flutter does not expand ICU `#`. Write the named number placeholder in each plural branch.
- Give numeric placeholders an `intl` format (usually `decimalPattern`).
- Keep storage keys, routes, analytics identifiers, asset names and external API values stable. Translate their display labels separately. User-created titles and names are content, not translation keys.
- Diagnostic logs and exception details stay developer-facing. Show localized errors to users.

## Audit source copy

- `fvm dart run tool/l10n_audit.dart` writes an AST-based JSON inventory. `--check` fails on probable UI literals. A zero count does not prove all copy is localized. Inspect helper-returned strings, defaults, enum labels, validation messages and strings from repositories.
- Widget tests must provide `AppLocalizations.localizationsDelegates` and `AppLocalizations.supportedLocales` to their app wrapper.

## Externally managed purchase copy

- The purchase sheet uses `RevenueCatUI.presentPaywall` (`lib/core/purchases/paywall_orchestrator.dart`). Its remote template and the store product titles, descriptions and prices are managed outside this repository. Catalog parity cannot verify them.
- Before release, verify each target language against the RevenueCat offering and the App Store and Play product metadata with an authorized account. Do not infer remote coverage from a localized fallback page.

## iOS resources

- Intent text uses `ios/Runner/Localizable.xcstrings`, registered in the Runner resource build phase. Add locale entries there. Do not add a second `Localizable.strings` table.
- App Shortcut phrases use `ios/Runner/<locale>.lproj/AppShortcuts.strings`, because `AppShortcuts.xcstrings` needs iOS 17 and the app supports iOS 15. Phrase keys use `${applicationName}`, and every translation must contain it.
- Native media bridge diagnostic details stay English. Their Dart callers map error codes to localized UI messages.
- Indonesian glossary: Anda, kreator, koin, akses, rangkaian harian.
