import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/placeholder_color.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_wall_grid.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/data/share/create_dynamic_link.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_hold_region.dart';
import 'package:Prism/features/day_night/day_night_support.dart';
import 'package:Prism/features/day_night/views/widgets/day_night_pick_sheet.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/features/folders/views/widgets/folder_sheet.dart';
import 'package:Prism/features/wallpaper_detail/biz/wallpaper_detail_rules.dart';
import 'package:Prism/features/wallpaper_detail/domain/entities/variant_group.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';

class WallpaperQuickActionRegion extends StatelessWidget {
  const WallpaperQuickActionRegion({
    super.key,
    required this.item,
    required this.child,
    this.onShowLessLikeThis,
    this.onResetOriginal,
    this.preview,
    this.readIsPinned,
    this.onTogglePin,
    this.variants,
    this.surface,
    this.tone,
  });

  final FeedItemEntity item;
  final Widget child;
  final VoidCallback? onShowLessLikeThis;
  final VoidCallback? onResetOriginal;
  final Widget? preview;

  /// Read when the menu opens: whether the wall is pinned, or null to hide Pin.
  final bool? Function()? readIsPinned;

  /// Pins or unpins the wall. Completes with null when the user did not go through with it.
  final Future<FavouritePinOutcome?> Function()? onTogglePin;

  /// The colour variants of this wall, for the one-tap light and dark pair.
  final VariantGroup? variants;

  /// Optional analytics surface override; defaults to enclosing [WallpaperImpression.surface] or source-derived surface.
  final AnalyticsSurfaceValue? surface;

  /// Optional precomputed placeholder tone so callers that already computed [placeholderColorOf] avoid recomputing it.
  final Color? tone;

  AnalyticsSurfaceValue _resolveSurface(BuildContext context) {
    final AnalyticsSurfaceValue? explicit = surface;
    if (explicit != null) return explicit;
    final WallpaperImpression? impression = context.findAncestorWidgetOfExactType<WallpaperImpression>();
    if (impression != null) return impression.surface;
    return switch (item.source) {
      WallpaperSource.wallhaven => AnalyticsSurfaceValue.homeWallhavenGrid,
      WallpaperSource.pexels => AnalyticsSurfaceValue.homePexelsGrid,
      _ => AnalyticsSurfaceValue.homeWallpaperGrid,
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    AnalyticsSurfaceValue? cachedSurface = surface;
    AnalyticsSurfaceValue resolveSurface() => cachedSurface ??= _resolveSurface(context);
    return WallpaperHoldRegion(
      identity: (item.source, item.id, item.thumbnailUrl),
      favouriteLabel: l10n.wallpaperFavourite,
      unfavouriteLabel: l10n.wallpaperUnfavourite,
      shareLabel: l10n.wallpaperShareLink,
      showLessLabel: onShowLessLikeThis == null ? null : l10n.wallpaperShowLessLikeThis,
      resetOriginalLabel: onResetOriginal == null ? null : l10n.wallpaperResetOriginal,
      saveToFolderLabel: l10n.foldersSaveToFolder,
      pinLabel: onTogglePin == null ? null : l10n.favouritePin,
      unpinLabel: l10n.favouriteUnpin,
      readIsPinned: readIsPinned,
      dayNightLabel: dayNightSupportedNow ? l10n.dayNightTitle : null,
      readIsFavourite: () => _isFavourite(item),
      tone: tone ?? placeholderColorOf(item, Theme.of(context).colorScheme.surface),
      preview: preview,
      previewBuilder: preview != null
          ? null
          : (_) => PrismImageTile(
              url: item.thumbnailUrl,
              fallbackUrl: item.source == WallpaperSource.prism ? null : item.fullUrl,
              borderRadius: PrismWallGrid.tileRadius,
            ),
      onOpened: (actionCount) => unawaited(
        analytics.track(
          QuickActionMenuOpenedEvent(
            itemId: item.id,
            provider: item.source.name,
            surface: resolveSurface(),
            actionCount: actionCount,
          ),
        ),
      ),
      onCancelled: () => unawaited(
        analytics.track(
          QuickActionSelectedEvent(
            action: 'none',
            itemId: item.id,
            provider: item.source.name,
            surface: resolveSurface(),
            result: QuickActionResultValue.cancelled,
          ),
        ),
      ),
      onAction: (action) => unawaited(
        _dispatch(
          context,
          item,
          action,
          surface: resolveSurface(),
          onShowLessLikeThis: onShowLessLikeThis,
          onResetOriginal: onResetOriginal,
          onTogglePin: onTogglePin,
          variants: variants,
        ),
      ),
      child: child,
    );
  }
}

bool _isFavourite(FeedItemEntity item) =>
    getIt<FavoritesLocalDataSource>().isWallFavourite(app_state.prismUser.id, favouriteKey(item.source, item.id));

/// A guest can share a link, tune the feed and undo edits. A guest can also remove a favourite kept on this device, but
/// adding one needs an account.
bool _needsAccount(WallpaperQuickAction action, FeedItemEntity item) => switch (action) {
  WallpaperQuickAction.share || WallpaperQuickAction.showLess || WallpaperQuickAction.resetOriginal => false,
  WallpaperQuickAction.favourite => !_isFavourite(item),
  WallpaperQuickAction.saveToFolder || WallpaperQuickAction.pin || WallpaperQuickAction.dayNight => true,
};

Future<void> _dispatch(
  BuildContext context,
  FeedItemEntity item,
  WallpaperQuickAction action, {
  required AnalyticsSurfaceValue surface,
  VoidCallback? onShowLessLikeThis,
  VoidCallback? onResetOriginal,
  Future<FavouritePinOutcome?> Function()? onTogglePin,
  VariantGroup? variants,
}) async {
  // Read before sign-in: the new account may already have this wall, and "Favourite" must not remove it there.
  final bool addFavourite = action == WallpaperQuickAction.favourite && !_isFavourite(item);
  final String? signInTitle = switch (action) {
    WallpaperQuickAction.favourite || WallpaperQuickAction.pin => context.l10n.coreSignInToFavouriteWallpaper,
    WallpaperQuickAction.saveToFolder => context.l10n.coreSignInToSaveWallpaper,
    _ => null,
  };
  if (_needsAccount(action, item) && !await requireSignedInAction(context, title: signInTitle)) {
    if (!app_state.prismUser.loggedIn) {
      unawaited(
        analytics.track(
          QuickActionSelectedEvent(
            action: action.name,
            itemId: item.id,
            provider: item.source.name,
            surface: surface,
            result: QuickActionResultValue.authRequired,
          ),
        ),
      );
    }
    return;
  }
  if (!context.mounted) return;
  QuickActionResultValue result = QuickActionResultValue.done;
  QuickActionResultValue resultOf(bool succeeded) =>
      succeeded ? QuickActionResultValue.done : QuickActionResultValue.failed;
  try {
    switch (action) {
      case WallpaperQuickAction.favourite:
        result = resultOf(await _toggleFavourite(context, item, favourite: addFavourite));
      case WallpaperQuickAction.share:
        result = resultOf(
          await copyWallpaperLink(
            item.id,
            item.source,
            item.fullUrl,
            item.thumbnailUrl,
            title: wallpaperPreviewTitle(context.l10n, item),
            core: item.wallpaperCore,
            context: context,
            l10n: context.l10n,
          ),
        );
      case WallpaperQuickAction.showLess:
        onShowLessLikeThis?.call();
      case WallpaperQuickAction.resetOriginal:
        onResetOriginal?.call();
      case WallpaperQuickAction.saveToFolder:
        result = switch (await showFolderSheet(context, FavouriteWallEntity.fromFeedItem(item))) {
          true => QuickActionResultValue.done,
          false => QuickActionResultValue.failed,
          null => QuickActionResultValue.cancelled,
        };
      case WallpaperQuickAction.pin:
        result = switch (await onTogglePin?.call()) {
          FavouritePinOutcome.done => QuickActionResultValue.done,
          FavouritePinOutcome.limit || FavouritePinOutcome.failed => QuickActionResultValue.failed,
          null => QuickActionResultValue.cancelled,
        };
      case WallpaperQuickAction.dayNight:
        final bool picked = await showDayNightPickSheet(context, item: item, variants: variants);
        if (!picked) result = QuickActionResultValue.cancelled;
    }
  } catch (error, stackTrace) {
    result = QuickActionResultValue.failed;
    logger.w('Quick action ${action.name} failed', error: error, stackTrace: stackTrace);
  }
  unawaited(
    analytics.track(
      QuickActionSelectedEvent(
        action: action.name,
        itemId: item.id,
        provider: item.source.name,
        surface: surface,
        result: result,
      ),
    ),
  );
}

Future<bool> _toggleFavourite(BuildContext context, FeedItemEntity item, {required bool favourite}) async {
  final AppLocalizations l10n = context.l10n;
  bool success = false;
  try {
    success = await context
        .favouriteWallsAdapter(listen: false)
        .favCheck(FavouriteWallEntity.fromFeedItem(item), desired: favourite);
  } catch (error, stackTrace) {
    logger.w('Favourite toggle from the tile menu failed', error: error, stackTrace: stackTrace);
  }
  if (success && favourite) {
    final FavouriteWallEntity wall = FavouriteWallEntity.fromFeedItem(item);
    toasts.success(
      l10n.wallpaperFavouriteAddedToast,
      action: (
        label: l10n.foldersAddToFolder,
        onPressed: () {
          if (context.mounted) unawaited(showFolderSheet(context, wall));
        },
      ),
    );
  } else if (success) {
    toasts.success(l10n.wallpaperFavouriteRemovedToast);
  } else {
    toasts.error(l10n.coreCouldNotUpdateFavourites);
  }
  return success;
}
