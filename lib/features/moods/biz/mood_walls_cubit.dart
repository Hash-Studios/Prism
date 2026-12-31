import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/moods/biz/moods_cubit.dart';
import 'package:Prism/features/moods/data/mood_repository_impl.dart';
import 'package:Prism/features/moods/domain/entities/wall_mood.dart';
import 'package:Prism/features/moods/domain/repositories/mood_repository.dart';
import 'package:Prism/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

sealed class MoodWallsState {
  const MoodWallsState();
}

final class MoodWallsLoading extends MoodWallsState {
  const MoodWallsLoading();
}

/// [walls] is empty when the mood has no walls the user can see.
final class MoodWallsLoaded extends MoodWallsState {
  const MoodWallsLoaded(this.walls);

  final List<PrismWallpaper> walls;
}

final class MoodWallsFailed extends MoodWallsState {
  const MoodWallsFailed();
}

/// The walls of one mood, ordered by the user's taste.
@injectable
class MoodWallsCubit extends Cubit<MoodWallsState> {
  MoodWallsCubit(this._repository, {@ignoreParam Future<int?> Function()? iosMajor})
    : _iosMajor = iosMajor ?? deviceIosMajor,
      super(const MoodWallsLoading()) {
    _visibility = _repository.watchVisibilityChanges().listen((_) => _reload());
  }

  final MoodRepository _repository;
  final Future<int?> Function() _iosMajor;
  late final StreamSubscription<void> _visibility;
  int _loadVersion = 0;
  ({WallMood mood, int? limit, List<String>? wallIds, AnalyticsSurfaceValue surface, String? sourceContext})? _request;

  void _reload() {
    final request = _request;
    if (request != null) {
      unawaited(
        load(
          request.mood,
          limit: request.limit,
          wallIds: request.wallIds,
          surface: request.surface,
          sourceContext: request.sourceContext,
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    await _visibility.cancel();
    return super.close();
  }

  /// Loads the first [limit] wall ids of [mood], or all of them when [limit] is null. A mood that this device does not
  /// show, for example from a link, loads no walls.
  Future<void> load(
    WallMood mood, {
    int? limit,
    List<String>? wallIds,
    AnalyticsSurfaceValue surface = AnalyticsSurfaceValue.moodScreen,
    String? sourceContext,
  }) async {
    if (isClosed) return;
    _request = (mood: mood, limit: limit, wallIds: wallIds, surface: surface, sourceContext: sourceContext);
    final String resolvedSourceContext = sourceContext ?? 'mood_walls_${mood.id}';
    final int loadVersion = ++_loadVersion;
    bool paintedCached = false;
    if (state is! MoodWallsLoaded && _repository is MoodRepositoryImpl) {
      final int? iosMajor = await _iosMajor();
      if (isClosed || loadVersion != _loadVersion) return;
      if (mood.shownOn(iosMajor: iosMajor)) {
        List<String>? cachedIds = wallIds;
        if (cachedIds == null) {
          final List<MoodList>? cachedMoods = await _repository.readCachedMoods();
          if (isClosed || loadVersion != _loadVersion) return;
          cachedIds = cachedMoods?.firstWhereOrNull((list) => list.mood == mood)?.wallIds;
        }
        if (cachedIds != null && cachedIds.isNotEmpty) {
          final List<PrismWallpaper>? cachedWalls = await _repository.readCachedMoodWalls(
            limit == null ? cachedIds : cachedIds.take(limit).toList(growable: false),
          );
          if (isClosed || loadVersion != _loadVersion) return;
          if (cachedWalls != null && cachedWalls.isNotEmpty) {
            paintedCached = true;
            emit(MoodWallsLoaded(cachedWalls));
          }
        }
      }
    }
    if (!paintedCached) emit(const MoodWallsLoading());
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final int? iosMajor = await _iosMajor();
      if (isClosed || loadVersion != _loadVersion) return;
      if (!mood.shownOn(iosMajor: iosMajor)) {
        emit(const MoodWallsLoaded(<PrismWallpaper>[]));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: surface,
              result: EventResultValue.empty,
              loadTimeMs: (stopwatch..stop()).elapsedMilliseconds,
              sourceContext: resolvedSourceContext,
              itemCount: 0,
            ),
          ),
        );
        return;
      }
      final List<String> ids;
      if (wallIds != null) {
        ids = wallIds;
      } else {
        final List<MoodList> moods = await _repository.fetchMoods();
        if (isClosed || loadVersion != _loadVersion) return;
        ids = moods.firstWhereOrNull((list) => list.mood == mood)?.wallIds ?? const <String>[];
      }
      final List<PrismWallpaper> walls = await _repository.fetchMoodWalls(
        limit == null ? ids : ids.take(limit).toList(growable: false),
      );
      if (!isClosed && loadVersion == _loadVersion) {
        emit(MoodWallsLoaded(walls));
        unawaited(
          analytics.track(
            SurfaceContentLoadedEvent(
              surface: surface,
              result: walls.isEmpty ? EventResultValue.empty : EventResultValue.success,
              loadTimeMs: (stopwatch..stop()).elapsedMilliseconds,
              sourceContext: resolvedSourceContext,
              itemCount: walls.length,
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      if (loadVersion != _loadVersion) return;
      logger.w('[MoodWallsCubit] load failed for ${mood.id}', error: error, stackTrace: stackTrace);
      if (!isClosed && !paintedCached) emit(const MoodWallsFailed());
      unawaited(
        analytics.track(
          SurfaceContentLoadedEvent(
            surface: surface,
            result: EventResultValue.failure,
            loadTimeMs: (stopwatch..stop()).elapsedMilliseconds,
            sourceContext: resolvedSourceContext,
            reason: AnalyticsReasonValue.error,
          ),
        ),
      );
    }
  }
}
