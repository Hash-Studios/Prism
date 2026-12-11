import 'dart:async';

import 'package:Prism/core/error/failure.dart';
import 'package:Prism/core/platform/system_color_schemes.dart';
import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/features/theme_mode/domain/entities/theme_preferences.dart';
import 'package:Prism/features/theme_mode/domain/repositories/theme_repository.dart';
import 'package:Prism/features/theme_mode/domain/usecases/theme_usecases.dart';
import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/theme/prism_theme_options.dart';
import 'package:bloc/bloc.dart';
import 'package:flutter/material.dart' show Brightness, ThemeMode;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'theme_event.j.dart';
part 'theme_state.j.dart';
part 'theme_bloc.j.freezed.dart';

@injectable
class ThemeBloc extends Bloc<ThemeEvent, ThemeState> {
  ThemeBloc(
    this._loadThemeUseCase,
    this._updateThemeUseCase,
    ThemeRepository repository,
    SystemColorSchemesSource systemColors,
  ) : _confirmed = repository.readSync(),
      super(ThemeState.fromPreferences(repository.readSync()).copyWith(system: systemColors.current)) {
    _accountChanges = repository.accountChanges.listen(
      (preferences) => add(ThemeEvent.accountSynced(preferences: preferences)),
    );
    _systemColorChanges = systemColors.changes.listen(
      (schemes) => add(ThemeEvent.systemColorsChanged(schemes: schemes)),
    );
    on<_SystemColorsChanged>((event, emit) => emit(state.copyWith(system: event.schemes)));
    on<_Started>(_onStarted);
    on<_AccountSynced>((event, emit) {
      _updateGeneration++;
      _confirmed = event.preferences;
      emit(
        state.copyWith(
          status: LoadStatus.success,
          light: event.preferences.light,
          dark: event.preferences.dark,
          mode: event.preferences.mode,
          failure: null,
        ),
      );
    });
    on<_LightThemeChanged>((event, emit) => _update(UpdateThemeParams(lightThemeId: event.themeId), emit));
    on<_LightAccentChanged>(
      (event, emit) => _update(UpdateThemeParams(lightAccentColorValue: event.accentColorValue), emit),
    );
    on<_DarkThemeChanged>(
      (event, emit) => _update(UpdateThemeParams(darkThemeId: event.themeId, mode: event.mode), emit),
    );
    on<_DarkAccentChanged>(
      (event, emit) => _update(UpdateThemeParams(darkAccentColorValue: event.accentColorValue), emit),
    );
    on<_AccentsChanged>(
      (event, emit) => _update(
        UpdateThemeParams(
          lightAccentColorValue: event.lightAccentColorValue,
          darkAccentColorValue: event.darkAccentColorValue,
        ),
        emit,
      ),
    );
    on<_ModeChanged>((event, emit) => _update(UpdateThemeParams(mode: event.mode), emit));
    _scheduleSeasonEnd();
  }

  static const int _legacyAmoledAccentValue = 0xff000000;

  final LoadThemeUseCase _loadThemeUseCase;
  final UpdateThemeUseCase _updateThemeUseCase;
  StreamSubscription<ThemePreferences>? _accountChanges;
  StreamSubscription<SystemColorSchemes?>? _systemColorChanges;
  Timer? _seasonEndTimer;
  int _updateGeneration = 0;
  ThemePreferences _confirmed;

  static bool _sameSelection(ThemeSelection a, ThemeSelection b) =>
      a.themeId == b.themeId && a.accentColorValue == b.accentColorValue;

  static int _accentAfterThemeChange(
    List<PrismThemeOption> options,
    String previousThemeId,
    int currentAccent,
    String newThemeId,
  ) {
    final int previousDefault = prismThemeById(options, previousThemeId)?.defaultAccentValue ?? prismDefaultAccentValue;
    final bool legacyAmoledAccent =
        previousThemeId == prismAmoledDarkThemeId && currentAccent == _legacyAmoledAccentValue;
    if (currentAccent != previousDefault && !legacyAmoledAccent) return currentAccent;
    return prismThemeById(options, newThemeId)?.defaultAccentValue ?? prismDefaultAccentValue;
  }

  static ThemePreferences _computeNextPreferences(ThemeState current, UpdateThemeParams params) {
    ThemeSelection light = current.light;
    if (params.lightThemeId != null) {
      light = ThemeSelection(
        themeId: params.lightThemeId!,
        accentColorValue: _accentAfterThemeChange(
          prismLightThemes,
          light.themeId,
          light.accentColorValue,
          params.lightThemeId!,
        ),
      );
    }
    if (params.lightAccentColorValue != null) {
      light = ThemeSelection(themeId: light.themeId, accentColorValue: params.lightAccentColorValue!);
    }

    ThemeSelection dark = current.dark;
    if (params.darkThemeId != null) {
      dark = ThemeSelection(
        themeId: params.darkThemeId!,
        accentColorValue: _accentAfterThemeChange(
          prismDarkThemes,
          dark.themeId,
          dark.accentColorValue,
          params.darkThemeId!,
        ),
      );
    }
    if (params.darkAccentColorValue != null) {
      dark = ThemeSelection(themeId: dark.themeId, accentColorValue: params.darkAccentColorValue!);
    }

    return ThemePreferences(light: light, dark: dark, mode: params.mode ?? current.mode);
  }

  /// Reloads when the next season that reverts ends, so a user on its theme goes back while the app is open.
  void _scheduleSeasonEnd() {
    final DateTime now = seasonNow();
    final Duration? left = seasonalThemes
        .where((season) => season.revertsAtEnd && !season.window.hasEnded(now))
        .map((season) => season.window.end.difference(now))
        .fold<Duration?>(null, (soonest, left) => soonest == null || left < soonest ? left : soonest);
    if (left == null) return;
    _seasonEndTimer = Timer(left, () {
      if (isClosed) return;
      add(const ThemeEvent.started());
      _scheduleSeasonEnd();
    });
  }

  @override
  Future<void> close() async {
    _seasonEndTimer?.cancel();
    await _accountChanges?.cancel();
    await _systemColorChanges?.cancel();
    return super.close();
  }

  Future<void> _onStarted(_Started event, Emitter<ThemeState> emit) async {
    emit(state.copyWith(status: LoadStatus.loading, failure: null));
    final result = await _loadThemeUseCase(const NoParams());
    result.fold(
      onSuccess: (preferences) {
        _updateGeneration++;
        _confirmed = preferences;
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.idle,
            light: preferences.light,
            dark: preferences.dark,
            mode: preferences.mode,
            failure: null,
          ),
        );
      },
      onFailure: (failure) =>
          emit(state.copyWith(status: LoadStatus.failure, actionStatus: ActionStatus.failure, failure: failure)),
    );
  }

  Future<void> _update(UpdateThemeParams params, Emitter<ThemeState> emit) async {
    final ThemeState previous = state;
    final int generation = ++_updateGeneration;
    final ThemePreferences optimistic = _computeNextPreferences(previous, params);
    emit(
      state.copyWith(
        status: LoadStatus.success,
        actionStatus: ActionStatus.success,
        light: optimistic.light,
        dark: optimistic.dark,
        mode: optimistic.mode,
        failure: null,
      ),
    );
    final result = await _updateThemeUseCase(params);
    if (_updateGeneration != generation) return;
    result.fold(
      onSuccess: (preferences) {
        _confirmed = preferences;
        if (_sameSelection(preferences.light, state.light) &&
            _sameSelection(preferences.dark, state.dark) &&
            preferences.mode == state.mode) {
          return;
        }
        emit(
          state.copyWith(
            status: LoadStatus.success,
            actionStatus: ActionStatus.success,
            light: preferences.light,
            dark: preferences.dark,
            mode: preferences.mode,
            failure: null,
          ),
        );
      },
      onFailure: (failure) => emit(
        state.copyWith(
          light: _confirmed.light,
          dark: _confirmed.dark,
          mode: _confirmed.mode,
          actionStatus: ActionStatus.failure,
          failure: failure,
        ),
      ),
    );
  }
}
