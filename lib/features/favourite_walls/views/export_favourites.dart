import 'dart:async';
import 'dart:io';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/library/data/favourites_export.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

Future<void> exportFavourites(BuildContext context, List<FavouriteWallEntity> walls) async {
  final AppLocalizations l10n = context.l10n;
  if (walls.isEmpty) {
    toasts.info(l10n.wallpaperFavouriteExportEmpty);
    return;
  }
  if (!await requireSignedInAction(context) || !context.mounted) return;
  final String userId = app_state.prismUser.id;
  final RenderObject? box = context.findRenderObject();
  final Rect origin = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : Rect.zero;
  try {
    final File file = await writeFavouritesExportFile(walls);
    if (!context.mounted || !app_state.prismUser.loggedIn || app_state.prismUser.id != userId) return;
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path)],
        sharePositionOrigin: origin.isEmpty ? const Rect.fromLTWH(1, 1, 1, 1) : origin,
      ),
    );
    unawaited(analytics.track(FavouritesExportedEvent(count: walls.length)));
  } catch (error, stackTrace) {
    logger.e('Could not export favourites', error: error, stackTrace: stackTrace, tag: favouritesExportSourceTag);
    toasts.error(l10n.wallpaperFavouriteExportError);
  }
}
