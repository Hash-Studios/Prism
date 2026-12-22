import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/features/prism_feed/domain/repositories/prism_wallpaper_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

part 'streak_shop_event.dart';
part 'streak_shop_state.dart';

@injectable
class StreakShopBloc extends Bloc<StreakShopEvent, StreakShopState> {
  StreakShopBloc(this._repository) : super(const StreakShopState()) {
    on<StreakShopLoaded>(_onLoaded);
  }

  final PrismWallpaperRepository _repository;

  Future<void> _onLoaded(StreakShopLoaded event, Emitter<StreakShopState> emit) async {
    emit(state.copyWith(status: StreakShopStatus.loading));
    final Stopwatch timer = Stopwatch()..start();

    final result = await _repository.fetchStreakShopWallpapers();

    result.fold(
      onSuccess: (items) {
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
        emit(state.copyWith(status: StreakShopStatus.failure));
      },
    );
  }
}
