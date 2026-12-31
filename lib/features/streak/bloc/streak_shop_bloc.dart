import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/user_blocks/blocked_creators.dart';
import 'package:Prism/core/user_blocks/blocked_creators_filter.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:Prism/features/user_blocks/domain/repositories/user_block_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

part 'streak_shop_event.dart';
part 'streak_shop_state.dart';

@injectable
class StreakShopBloc extends Bloc<StreakShopEvent, StreakShopState> {
  StreakShopBloc(this._repository, {@ignoreParam DurableJsonStore? store})
    : _store = store ?? DurableJsonStore('streak_shop_snapshots'),
      super(const StreakShopState()) {
    on<StreakShopLoaded>(_onLoaded);
    on<_ShopBlocksChanged>((_, emit) async {
      final List<PrismWallpaper> visible = _visible(state.items);
      if (visible.length != state.items.length) emit(state.copyWith(items: visible));
      if (_blocks?.blockedCreators is! KnownBlockedCreators) return;
      final bool blocksWereUnknown = _blocksWereUnknown;
      _blocksWereUnknown = false;
      final List<PrismWallpaper>? disk = blocksWereUnknown && _rawItems == null ? await _readCached() : null;
      if (emit.isDone) return;
      final List<PrismWallpaper> saved = _visible(_rawItems ?? disk ?? const <PrismWallpaper>[]);
      if (saved.length > state.items.length) {
        emit(state.copyWith(status: StreakShopStatus.success, items: saved));
      } else if (blocksWereUnknown && state.items.isEmpty && state.status == StreakShopStatus.failure) {
        add(const StreakShopLoaded());
      }
    });
    _blockChanges = _blocks?.watchBlockedCreators().listen((_) {
      if (!isClosed) add(const _ShopBlocksChanged());
    });
  }

  static const String _snapshotKey = 'items';

  final PrismWallpaperRepository _repository;
  final DurableJsonStore _store;
  late final StreamSubscription<BlockedCreators>? _blockChanges;

  List<PrismWallpaper>? _rawItems;

  /// The last load could not show the saved shop, because the block list had not loaded.
  bool _blocksWereUnknown = false;

  static UserBlockRepository? get _blocks =>
      getIt.isRegistered<UserBlockRepository>() ? getIt<UserBlockRepository>() : null;

  @override
  Future<void> close() async {
    await _blockChanges?.cancel();
    await super.close();
  }

  static List<PrismWallpaper> _visible(List<PrismWallpaper> items) {
    final BlockedCreators blocked = _blocks?.blockedCreators ?? const UnknownBlockedCreators();
    return items.where((wall) => !BlockedCreatorsFilter.hidesCreatorUid(wall.core.authorUid, blocked)).toList();
  }

  Future<void> _onLoaded(StreakShopLoaded event, Emitter<StreakShopState> emit) async {
    _blocksWereUnknown = _blocks?.blockedCreators is UnknownBlockedCreators;
    final List<PrismWallpaper> shown = _visible(state.items);
    if (shown.length != state.items.length) emit(state.copyWith(items: shown));
    bool paintedCached = shown.isNotEmpty;
    if (!paintedCached) {
      final List<PrismWallpaper>? cached = await _readCached();
      if (emit.isDone) return;
      if (cached != null) {
        _rawItems = cached;
        final List<PrismWallpaper> visible = _visible(cached);
        if (visible.isNotEmpty) {
          paintedCached = true;
          emit(state.copyWith(status: StreakShopStatus.success, items: visible));
        }
      }
    }
    if (!paintedCached) {
      emit(state.copyWith(status: StreakShopStatus.loading));
    }
    final Stopwatch timer = Stopwatch()..start();

    final result = await _repository.fetchStreakShopWallpapers();

    result.fold(
      onSuccess: (items) {
        _rawItems = items;
        unawaited(_writeCached(items));
        unawaited(
          analytics.track(
            StreakShopLoadedEvent(
              result: BinaryResultValue.success,
              itemCount: items.length,
              durationMs: timer.elapsedMilliseconds,
            ),
          ),
        );
        emit(state.copyWith(status: StreakShopStatus.success, items: _visible(items)));
      },
      onFailure: (_) {
        unawaited(
          analytics.track(
            StreakShopLoadedEvent(result: BinaryResultValue.failure, durationMs: timer.elapsedMilliseconds),
          ),
        );
        if (!paintedCached && state.items.isEmpty) {
          emit(state.copyWith(status: StreakShopStatus.failure));
        }
      },
    );
  }

  Future<List<PrismWallpaper>?> _readCached() async {
    try {
      final Object? raw = (await _store.read(_snapshotKey))?['items'];
      if (raw is! List) return null;
      final List<PrismWallpaper> walls = <PrismWallpaper>[];
      for (final Object? entry in raw) {
        if (entry is! Map) continue;
        final FeedItemEntity? decoded = decodeFeedItem(toJsonMap(entry));
        if (decoded is PrismFeedItem) walls.add(decoded.wallpaper);
      }
      return walls;
    } on Object {
      return null;
    }
  }

  Future<void> _writeCached(List<PrismWallpaper> items) async {
    try {
      await _store.write(_snapshotKey, <String, Object?>{
        'items': items
            .map((PrismWallpaper wall) => encodeFeedItem(PrismFeedItem(id: wall.id, wallpaper: wall)))
            .toList(growable: false),
      });
    } on Object {}
  }
}

class _ShopBlocksChanged extends StreakShopEvent {
  const _ShopBlocksChanged();
}
