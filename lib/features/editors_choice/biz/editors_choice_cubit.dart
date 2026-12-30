import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/editors_choice/data/editors_choice_repository_impl.dart';
import 'package:Prism/features/editors_choice/domain/editors_choice_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

sealed class EditorsChoiceState {
  const EditorsChoiceState();
}

final class EditorsChoiceLoading extends EditorsChoiceState {
  const EditorsChoiceLoading();
}

/// [walls] is empty when there are no picks the user can see.
final class EditorsChoiceLoaded extends EditorsChoiceState {
  const EditorsChoiceLoaded(this.walls);

  final List<PrismWallpaper> walls;
}

final class EditorsChoiceFailed extends EditorsChoiceState {
  const EditorsChoiceFailed();
}

/// The Editors' Choice picks, newest pick first.
@injectable
class EditorsChoiceCubit extends Cubit<EditorsChoiceState> {
  EditorsChoiceCubit(this._repository) : super(const EditorsChoiceLoading()) {
    _pickChanges = _repository.watchPickChanges().listen((_) {
      final ({int limit, AnalyticsSurfaceValue surface, String sourceContext})? request = _request;
      if (request != null) {
        unawaited(load(limit: request.limit, surface: request.surface, sourceContext: request.sourceContext));
      }
    });
  }

  final EditorsChoiceRepository _repository;
  late final StreamSubscription<void> _pickChanges;
  ({int limit, AnalyticsSurfaceValue surface, String sourceContext})? _request;
  int _loadVersion = 0;

  @override
  Future<void> close() async {
    await _pickChanges.cancel();
    return super.close();
  }

  /// Admin only. Sets or clears one pick. Throws [EditorsChoiceNotEligible] when the server refuses the wall.
  Future<void> setPick({required String wallDocId, required bool picked}) =>
      _repository.setPick(wallDocId: wallDocId, picked: picked);

  /// Loads the newest [limit] picks.
  Future<void> load({
    required int limit,
    AnalyticsSurfaceValue surface = AnalyticsSurfaceValue.editorsChoiceScreen,
    String sourceContext = 'editors_choice_load',
  }) async {
    if (isClosed) return;
    _request = (limit: limit, surface: surface, sourceContext: sourceContext);
    final int loadVersion = ++_loadVersion;
    bool paintedCached = false;
    if (state is! EditorsChoiceLoaded && _repository is EditorsChoiceRepositoryImpl) {
      final List<PrismWallpaper>? cached = await _repository.readCachedPicks(limit: limit);
      if (isClosed || loadVersion != _loadVersion) return;
      if (cached != null) {
        paintedCached = true;
        emit(EditorsChoiceLoaded(cached));
      }
    }
    if (!paintedCached) emit(const EditorsChoiceLoading());
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final List<PrismWallpaper> walls = await _repository.fetchPicks(limit: limit);
      if (!isClosed && loadVersion == _loadVersion) {
        emit(EditorsChoiceLoaded(walls));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: surface,
              result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: (stopwatch..stop()).elapsedMilliseconds,
              sourceContext: sourceContext,
              itemCount: walls.length,
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      if (loadVersion != _loadVersion) return;
      logger.w('[EditorsChoiceCubit] load failed', error: error, stackTrace: stackTrace);
      if (!isClosed && !paintedCached) emit(const EditorsChoiceFailed());
      unawaited(
        analytics.track(
          SurfaceContentLoadedEvent(
            surface: surface,
            result: EventResultValue.failure,
            loadTimeMs: (stopwatch..stop()).elapsedMilliseconds,
            sourceContext: sourceContext,
            reason: AnalyticsReasonValue.error,
          ),
        ),
      );
    }
  }
}
