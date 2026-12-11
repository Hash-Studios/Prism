import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/biz/favourite_counts_cubit.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/domain/repositories/favourite_counts_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum FavouritePinOutcome { done, limit, failed }

class FavouriteWallsAdapter {
  FavouriteWallsAdapter(BuildContext context, {required bool listen})
    : _bloc = listen ? context.watch<FavouriteWallsBloc>() : context.read<FavouriteWallsBloc>();

  static int _lastOperationId = 0;

  final FavouriteWallsBloc _bloc;

  Future<List<FavouriteWallEntity>?> getDataBase({bool forceRefresh = false}) async {
    await _ensureLoaded(forceRefresh: forceRefresh);
    final LoadStatus status = _bloc.state.status;
    return status == LoadStatus.initial || status == LoadStatus.failure ? null : _bloc.state.items;
  }

  /// Pass [desired] with the state the heart is going to show, so the tap never undoes a favourite that
  /// the list has not loaded yet.
  Future<bool> favCheck(FavouriteWallEntity wall, {bool? desired}) async {
    if (wall.id.isEmpty) {
      return false;
    }

    return _runAction(
      (int id) => FavouriteWallsEvent.toggleRequested(wall: wall, desired: desired, operationId: id),
      optimisticDeltasFor: (FavouriteWallsState state) {
        if (wall.source != WallpaperSource.prism) return const <String, int>{};
        final bool currentlySaved = state.containsKey(wall.key);
        final bool nextSaved = desired ?? !currentlySaved;
        if (nextSaved == currentlySaved) return const <String, int>{};
        return <String, int>{wall.id: nextSaved ? 1 : -1};
      },
    );
  }

  Future<bool> deleteData() => _runAction(
    (int id) => FavouriteWallsEvent.clearRequested(operationId: id),
    optimisticDeltasFor: (FavouriteWallsState state) => <String, int>{
      for (final FavouriteWallEntity wall in state.items)
        if (wall.source == WallpaperSource.prism) wall.id: -1,
    },
  );

  /// [keys] are favourite keys (FavouriteWallEntity.key).
  Future<bool> removeWalls(List<String> keys) {
    final Set<String> keySet = keys.toSet();
    return _runAction(
      (int id) => FavouriteWallsEvent.removeRequested(wallIds: keys, operationId: id),
      optimisticDeltasFor: (FavouriteWallsState state) => <String, int>{
        for (final FavouriteWallEntity wall in state.items)
          if (wall.source == WallpaperSource.prism && keySet.contains(wall.key)) wall.id: -1,
      },
    );
  }

  Future<bool> restoreWalls(List<FavouriteWallEntity> walls) => _runAction(
    (int id) => FavouriteWallsEvent.restoreRequested(walls: walls, operationId: id),
    optimisticDeltasFor: (FavouriteWallsState state) => <String, int>{
      for (final FavouriteWallEntity wall in walls)
        if (wall.source == WallpaperSource.prism && !state.containsKey(wall.key)) wall.id: 1,
    },
  );

  /// [key] is the favourite key (FavouriteWallEntity.key).
  Future<FavouritePinOutcome> setPinned(String key, {required bool pinned}) async {
    await _ensureLoaded();
    final FavouriteWallsState completed = await _dispatch(
      (int id) => FavouriteWallsEvent.pinRequested(wallId: key, pinned: pinned, operationId: id),
    );
    if (completed.actionStatus == ActionStatus.success) return FavouritePinOutcome.done;
    return completed.failure is FavouritePinLimitFailure ? FavouritePinOutcome.limit : FavouritePinOutcome.failed;
  }

  Future<bool> _runAction(
    FavouriteWallsEvent Function(int operationId) eventFor, {
    Map<String, int> Function(FavouriteWallsState state)? optimisticDeltasFor,
  }) async {
    await _ensureLoaded();
    final before = _bloc.state.items
        .where((wall) => wall.source == WallpaperSource.prism)
        .map((wall) => wall.id)
        .toSet();
    final Map<String, int> appliedDeltas = _applyOptimisticCountDeltas(optimisticDeltasFor?.call(_bloc.state));
    final completed = await _dispatch(eventFor);
    final success = completed.actionStatus == ActionStatus.success;
    if (success) {
      final after = completed.items
          .where((wall) => wall.source == WallpaperSource.prism)
          .map((wall) => wall.id)
          .toSet();
      if (getIt.isRegistered<FavouriteCountsCubit>()) {
        final FavouriteCountsCubit countsCubit = getIt<FavouriteCountsCubit>();
        final Set<String> changedIds = <String>{
          ...before.difference(after),
          ...after.difference(before),
          ...appliedDeltas.keys,
        };
        for (final id in changedIds) {
          countsCubit.refreshAfterChange(id);
        }
      }
    } else if (appliedDeltas.isNotEmpty) {
      _revertOptimisticCountDeltas(appliedDeltas);
    }
    return success;
  }

  Map<String, int> _applyOptimisticCountDeltas(Map<String, int>? deltas) {
    if (deltas == null || deltas.isEmpty || !getIt.isRegistered<FavouriteCountsCubit>()) {
      return const <String, int>{};
    }
    final FavouriteCountsCubit countsCubit = getIt<FavouriteCountsCubit>();
    final Map<String, int> applied = <String, int>{};
    for (final MapEntry<String, int> entry in deltas.entries) {
      final String? statsId = prismStatsId(entry.key);
      if (statsId == null) continue;
      final int? beforeCount = countsCubit.state[statsId]?.favourites;
      if (beforeCount == null) continue;
      final int clampedNext = beforeCount + entry.value < 0 ? 0 : beforeCount + entry.value;
      final int effectiveDelta = clampedNext - beforeCount;
      if (effectiveDelta == 0) continue;
      countsCubit.applyOptimisticFavouriteDelta(entry.key, effectiveDelta);
      applied[entry.key] = effectiveDelta;
    }
    return applied;
  }

  void _revertOptimisticCountDeltas(Map<String, int> appliedDeltas) {
    if (!getIt.isRegistered<FavouriteCountsCubit>()) return;
    final FavouriteCountsCubit countsCubit = getIt<FavouriteCountsCubit>();
    for (final MapEntry<String, int> entry in appliedDeltas.entries) {
      countsCubit.applyOptimisticFavouriteDelta(entry.key, -entry.value);
    }
  }

  Future<FavouriteWallsState> _dispatch(FavouriteWallsEvent Function(int operationId) eventFor) {
    final int operationId = ++_lastOperationId;
    final completion = _bloc.stream.firstWhere((state) => state.completedOperationId == operationId);
    _bloc.add(eventFor(operationId));
    return completion;
  }

  Future<void> _ensureLoaded({bool forceRefresh = false}) async {
    final userId = app_state.prismUser.id;

    if (_bloc.state.userId != userId || _bloc.state.status == LoadStatus.initial) {
      await _dispatch((int id) => FavouriteWallsEvent.started(userId: userId, operationId: id));
    } else if (forceRefresh || _bloc.state.status == LoadStatus.failure) {
      await _dispatch((int id) => FavouriteWallsEvent.refreshRequested(operationId: id));
    }
  }
}

extension FavouriteWallsBlocAdapterX on BuildContext {
  FavouriteWallsAdapter favouriteWallsAdapter({bool listen = true}) {
    return FavouriteWallsAdapter(this, listen: listen);
  }
}
