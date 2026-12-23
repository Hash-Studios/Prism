import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_choice.dart';
import 'package:Prism/features/wallpaper_position/domain/entities/wallpaper_placement.dart';
import 'package:Prism/features/wallpaper_position/domain/repositories/wallpaper_position_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'wallpaper_position_event.j.dart';
part 'wallpaper_position_state.j.dart';
part 'wallpaper_position_bloc.j.freezed.dart';

@injectable
class WallpaperPositionBloc extends Bloc<WallpaperPositionEvent, WallpaperPositionState> {
  WallpaperPositionBloc(this._repository) : super(WallpaperPositionState.initial()) {
    on<_Started>(_onStarted);
    on<_FitChanged>((event, emit) {
      if (event.fit != state.placement.fit) _everAdjusted = true;
      emit(
        state.copyWith(
          placement: state.placement.copyWith(fit: event.fit),
          syncToken: state.syncToken + 1,
        ),
      );
    });
    on<_Moved>((event, emit) {
      if (event.zoom != 1.0) _everZoomed = true;
      if (event.dx != 0.0 || event.dy != 0.0) _everPanned = true;
      if (_everZoomed || _everPanned) _everAdjusted = true;
      emit(
        state.copyWith(
          placement: state.placement.copyWith(dx: event.dx, dy: event.dy, zoom: event.zoom),
        ),
      );
    });
    on<_DimChanged>((event, emit) {
      if (event.dim != state.placement.dim) _everAdjusted = true;
      emit(state.copyWith(placement: state.placement.copyWith(dim: event.dim)));
    });
    on<_PreviewModeChanged>(
      (event, emit) => emit(state.copyWith(placement: state.placement.copyWith(previewMode: event.mode))),
    );
    on<_ResetRequested>((event, emit) {
      _resetCount++;
      emit(
        state.copyWith(
          placement: WallpaperPlacement(previewMode: state.placement.previewMode),
          syncToken: state.syncToken + 1,
        ),
      );
    });
    on<_DoneRequested>(_onDoneRequested);
  }

  final WallpaperPositionRepository _repository;
  bool _openedTracked = false;
  bool _everAdjusted = false;
  bool _everZoomed = false;
  bool _everPanned = false;
  int _resetCount = 0;
  int? _lastLoadMs;
  int? _lastRenderMs;

  bool get everAdjusted => _everAdjusted;
  bool get everZoomed => _everZoomed;
  bool get everPanned => _everPanned;
  int get resetCount => _resetCount;
  int? get lastLoadMs => _lastLoadMs;
  int? get lastRenderMs => _lastRenderMs;

  Future<void> _onStarted(_Started event, Emitter<WallpaperPositionState> emit) async {
    emit(WallpaperPositionState.initial());
    if (!_openedTracked) {
      _openedTracked = true;
      unawaited(analytics.track(WallpaperPositionOpenedEvent(source: event.entryPoint ?? 'unknown')));
    }
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final PlacementSource source = await _repository.load(event.imageUrl);
      stopwatch.stop();
      _lastLoadMs = stopwatch.elapsedMilliseconds;
      if (isClosed) {
        source.image.dispose();
        return;
      }
      emit(state.copyWith(status: WallpaperPositionStatus.ready, source: source));
    } catch (error, stackTrace) {
      stopwatch.stop();
      _lastLoadMs = stopwatch.elapsedMilliseconds;
      logger.w('WallpaperPositionBloc: could not load the wallpaper', error: error, stackTrace: stackTrace);
      if (!isClosed) emit(state.copyWith(status: WallpaperPositionStatus.failed));
    }
  }

  Future<void> _onDoneRequested(_DoneRequested event, Emitter<WallpaperPositionState> emit) async {
    final PlacementSource? source = state.source;
    if (source == null || state.status != WallpaperPositionStatus.ready) return;
    final WallpaperPlacement placement = state.placement;
    emit(state.copyWith(status: WallpaperPositionStatus.rendering));
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final File file = await _repository.render(source, placement, event.outputSize);
      stopwatch.stop();
      _lastRenderMs = stopwatch.elapsedMilliseconds;
      if (isClosed) {
        await PlacedWallpaper(path: file.path, placement: placement).discard();
        return;
      }
      emit(
        state.copyWith(
          status: WallpaperPositionStatus.ready,
          placed: PlacedWallpaper(path: file.path, placement: placement),
          placedToken: state.placedToken + 1,
        ),
      );
    } catch (error, stackTrace) {
      stopwatch.stop();
      _lastRenderMs = stopwatch.elapsedMilliseconds;
      logger.e('WallpaperPositionBloc: could not render the wallpaper', error: error, stackTrace: stackTrace);
      if (!isClosed) {
        emit(state.copyWith(status: WallpaperPositionStatus.ready, renderErrorToken: state.renderErrorToken + 1));
      }
    }
  }

  @override
  Future<void> close() {
    state.source?.image.dispose();
    return super.close();
  }
}
