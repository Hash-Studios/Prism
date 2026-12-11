part of 'theme_bloc.j.dart';

@freezed
abstract class ThemeEvent with _$ThemeEvent {
  const factory ThemeEvent.started() = _Started;
  const factory ThemeEvent.accountSynced({required ThemePreferences preferences}) = _AccountSynced;
  const factory ThemeEvent.lightThemeChanged({required String themeId}) = _LightThemeChanged;
  const factory ThemeEvent.lightAccentChanged({required int accentColorValue}) = _LightAccentChanged;
  const factory ThemeEvent.darkThemeChanged({required String themeId, ThemeMode? mode}) = _DarkThemeChanged;
  const factory ThemeEvent.darkAccentChanged({required int accentColorValue}) = _DarkAccentChanged;
  const factory ThemeEvent.accentsChanged({int? lightAccentColorValue, int? darkAccentColorValue}) = _AccentsChanged;
  const factory ThemeEvent.modeChanged({required ThemeMode mode}) = _ModeChanged;
  const factory ThemeEvent.systemColorsChanged({SystemColorSchemes? schemes}) = _SystemColorsChanged;
}
