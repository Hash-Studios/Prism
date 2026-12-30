import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/offline/durable_json_store.dart';
import 'package:Prism/core/utils/json_utils.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/category_feed/data/feed_item_cache_codec.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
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
  }

  static const String _snapshotKey = 'items';

  final PrismWallpaperRepository _repository;
  final DurableJsonStore _store;

  Future<void> _onLoaded(StreakShopLoaded event, Emitter<StreakShopState> emit) async {
    bool paintedCached = state.items.isNotEmpty;
    if (!paintedCached) {
      final List<PrismWallpaper>? cached = await _readCached();
      if (emit.isDone) return;
      if (cached != null && cached.isNotEmpty) {
        paintedCached = true;
        emit(state.copyWith(status: StreakShopStatus.success, items: cached));
      }
    }
    if (!paintedCached) {
      emit(state.copyWith(status: StreakShopStatus.loading));
    }
    final Stopwatch timer = Stopwatch()..start();

    final result = await _repository.fetchStreakShopWallpapers();

    result.fold(
      onSuccess: (items) {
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
        emit(state.copyWith(status: StreakShopStatus.success, items: items));
      },
      onFailure: (_) {
        unawaited(
          analytics.track(
            StreakShopLoadedEvent(result: BinaryResultValue.failure, durationMs: timer.elapsedMilliseconds),
          ),
        );
        if (!paintedCached) {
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
