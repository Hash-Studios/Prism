import 'dart:io';

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/platform/pigeon/prism_media_api.g.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism_loader.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/wallpaper_history/wallpaper_history.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The tab a lock screen wall came from. The name goes into the `set_wall_pair` event.
enum PairSource { favourites, downloads, history }

/// One wall in the picker.
class PairCandidate {
  const PairCandidate({required this.fullUrl, required this.thumbnailUrl, this.wallpaperId, this.wallpaperSource});

  final String fullUrl;
  final String thumbnailUrl;
  final String? wallpaperId;
  final WallpaperSource? wallpaperSource;
}

/// The wall the user picked for the lock screen.
class PairPick {
  const PairPick({required this.source, required this.candidate});

  final PairSource source;
  final PairCandidate candidate;
}

/// Opens the picker with the user's favourites, downloads and history.
Future<PairPick?> showPairPickerSheet(BuildContext context, {String? excludeUrl}) {
  final List<PairCandidate> favourites = _favouriteCandidates(context);
  final List<PairCandidate> history = _historyCandidates();
  return showPrismSheet<PairPick>(
    context,
    detents: const <PrismSheetDetent>[PrismSheetDetent.large],
    builder: (_) => PairPickerSheet(
      favourites: _without(favourites, excludeUrl),
      history: _without(history, excludeUrl),
      loadDownloads: () async => _without(await _downloadCandidates(), excludeUrl),
    ),
  );
}

List<PairCandidate> _without(List<PairCandidate> items, String? url) =>
    url == null || url.isEmpty ? items : items.where((item) => item.fullUrl != url).toList(growable: false);

List<PairCandidate> _favouriteCandidates(BuildContext context) {
  try {
    return context
        .read<FavouriteWallsBloc>()
        .state
        .items
        .map(
          (wall) => PairCandidate(
            fullUrl: wall.fullUrl,
            thumbnailUrl: wall.thumbnailUrl,
            wallpaperId: wall.id,
            wallpaperSource: wall.source,
          ),
        )
        .where(
          (item) =>
              item.fullUrl.isNotEmpty ||
              (item.wallpaperSource == WallpaperSource.prism && (item.wallpaperId?.isNotEmpty ?? false)),
        )
        .toList(growable: false);
  } catch (error) {
    logger.w('Pair picker: no favourites available', error: error);
    return const <PairCandidate>[];
  }
}

List<PairCandidate> _historyCandidates() {
  try {
    final Set<String> seen = <String>{};
    return WallpaperHistoryStore.instance
        .items()
        .where((item) => seen.add(item.identity))
        .map(
          (item) => PairCandidate(
            fullUrl: item.fullUrl,
            thumbnailUrl: item.thumbnailUrl,
            wallpaperId: item.wallpaperId,
            wallpaperSource: WallpaperSourceX.fromWire(item.source),
          ),
        )
        .toList(growable: false);
  } catch (error) {
    logger.w('Pair picker: no history available', error: error);
    return const <PairCandidate>[];
  }
}

Future<List<PairCandidate>> _downloadCandidates() async {
  try {
    final DownloadItemsResult result = await PrismMediaHostApi().listDownloads();
    if (!result.success) return const <PairCandidate>[];
    return result.items
        .where((path) => File(path).existsSync())
        .map((path) => PairCandidate(fullUrl: path, thumbnailUrl: path))
        .toList(growable: false);
  } catch (error) {
    logger.w('Pair picker: could not list downloads', error: error);
    return const <PairCandidate>[];
  }
}

/// Tabs of walls to choose the lock screen wall from. A tap on a wall closes the sheet with that pick.
class PairPickerSheet extends StatelessWidget {
  const PairPickerSheet({super.key, required this.favourites, required this.history, required this.loadDownloads});

  final List<PairCandidate> favourites;
  final List<PairCandidate> history;
  final Future<List<PairCandidate>> Function() loadDownloads;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return PrismSheetBody(
      title: l10n.corePairPickerTitle,
      childScrolls: true,
      child: DefaultTabController(
        length: PairSource.values.length,
        child: Column(
          children: <Widget>[
            PrismTabBar(
              tabs: <Widget>[
                Text(l10n.corePairPickerFavourites),
                Text(l10n.corePairPickerDownloads),
                Text(l10n.corePairPickerHistory),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: <Widget>[
                  _PairGrid(source: PairSource.favourites, load: () async => favourites),
                  _PairGrid(source: PairSource.downloads, load: loadDownloads),
                  _PairGrid(source: PairSource.history, load: () async => history),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PairGrid extends StatelessWidget {
  const _PairGrid({required this.source, required this.load});

  final PairSource source;
  final Future<List<PairCandidate>> Function() load;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppLocalizations l10n = context.l10n;
    final String emptyText = switch (source) {
      PairSource.favourites => l10n.corePairPickerNoFavourites,
      PairSource.downloads => l10n.corePairPickerNoDownloads,
      PairSource.history => l10n.corePairPickerNoHistory,
    };
    return FutureBuilder<List<PairCandidate>>(
      future: load(),
      builder: (context, snapshot) {
        final List<PairCandidate>? items = snapshot.data ?? (snapshot.hasError ? const <PairCandidate>[] : null);
        if (items == null) {
          return const Center(child: PrismLoader());
        }
        if (items.isEmpty) {
          return Center(
            child: Text(emptyText, style: PrismTextStyles.body(context).copyWith(color: scheme.secondary)),
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: 16),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.56,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final PairCandidate item = items[index];
            return Semantics(
              button: true,
              label: l10n.corePairPickerUseWallpaper,
              child: InkWell(
                borderRadius: BorderRadius.circular(PrismRadius.tile),
                onTap: () => Navigator.of(context).pop(PairPick(source: source, candidate: item)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(PrismRadius.tile),
                  child: _Thumbnail(item.thumbnailUrl),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.url);

  final String url;

  @override
  Widget build(BuildContext context) {
    final Widget placeholder = ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);
    if (url.startsWith('http')) {
      return CachedNetworkImage(
        cacheManager: PrismImageCache.instance,
        imageUrl: url,
        fit: BoxFit.cover,
        memCacheWidth: 300,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      );
    }
    return Image.file(File(url), fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, _, _) => placeholder);
  }
}
