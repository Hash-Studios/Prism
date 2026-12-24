part of 'favourite_walls_bloc.j.dart';

final Expando<Set<String>> _favouriteStateKeySetCache = Expando<Set<String>>('favouriteWallsStateKeys');
final Expando<List<FavouriteWallEntity>> _favouriteStateVisibleCache = Expando<List<FavouriteWallEntity>>(
  'favouriteWallsStateVisible',
);

@freezed
abstract class FavouriteWallsState with _$FavouriteWallsState {
  const factory FavouriteWallsState({
    required LoadStatus status,
    required ActionStatus actionStatus,
    required String userId,
    required List<FavouriteWallEntity> items,
    @Default(FavouriteSort.recentlyAdded) FavouriteSort sort,
    WallpaperSource? sourceFilter,
    @Default('') String query,
    @Default(0) int completedOperationId,
    Failure? failure,
  }) = _FavouriteWallsState;

  const FavouriteWallsState._();

  factory FavouriteWallsState.initial() => const FavouriteWallsState(
    status: LoadStatus.initial,
    actionStatus: ActionStatus.idle,
    userId: '',
    items: <FavouriteWallEntity>[],
  );

  Set<String> get _keySet {
    final Set<String>? cached = _favouriteStateKeySetCache[this];
    if (cached != null) return cached;
    final Set<String> keys = items.isEmpty
        ? const <String>{}
        : <String>{for (final FavouriteWallEntity item in items) item.key};
    _favouriteStateKeySetCache[this] = keys;
    return keys;
  }

  /// O(1) membership check by favourite key (`FavouriteWallEntity.key`).
  bool containsKey(String key) => key.isNotEmpty && _keySet.contains(key);

  int get pinnedCount => items.where((wall) => wall.pinned).length;

  bool get hasActiveFilter => sourceFilter != null || query.trim().isNotEmpty;

  List<FavouriteWallEntity> get visibleItems {
    final List<FavouriteWallEntity>? cached = _favouriteStateVisibleCache[this];
    if (cached != null) return cached;
    final List<FavouriteWallEntity> computed = applyFavouritesView(
      items,
      sort: sort,
      source: sourceFilter,
      query: query,
    );
    _favouriteStateVisibleCache[this] = computed;
    return computed;
  }
}
