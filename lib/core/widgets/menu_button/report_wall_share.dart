import 'dart:async';

import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/view_stats/view_stats_repository.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/features/wallpaper_detail/domain/usecases/wallpaper_stats_usecases.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;

/// Counts a finished share of a Prism wall and says so when it completes the "Share a wallpaper" quest.
Future<void> reportWallShare(String id, WallpaperSource source, AppLocalizations l10n) async {
  if (source != WallpaperSource.prism ||
      id.isEmpty ||
      BundledWallpapers.isStarterIdentity(id, source) ||
      !app_state.prismUser.loggedIn ||
      !getIt.isRegistered<RecordWallpaperActionUseCase>()) {
    return;
  }
  final String owner = app_state.prismUser.id;
  final int session = CoinsService.instance.economySession;
  try {
    final WallpaperActionReceipt? receipt = (await getIt<RecordWallpaperActionUseCase>()(
      id,
      WallpaperAction.share,
    )).data;
    if (receipt == null ||
        receipt.coins <= 0 ||
        !app_state.prismUser.loggedIn ||
        owner != app_state.prismUser.id ||
        session != CoinsService.instance.economySession) {
      return;
    }
    toasts.success(l10n.economyQuestDoneMessage(receipt.coins, 0));
    unawaited(CoinsService.instance.refreshBalance().catchError((Object _) => app_state.prismUser.coins));
  } catch (error, stackTrace) {
    logger.w('Share action record failed', error: error, stackTrace: stackTrace);
  }
}
