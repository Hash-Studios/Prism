import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/content_load_tracker.dart';
import 'package:Prism/core/analytics/trackers/scroll_milestone_tracker.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/platform/share_service.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/premium_wall_utils.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/menu_button/circular_menu_button.dart';
import 'package:Prism/core/widgets/menu_button/set_wallpaper_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/core/widgets/selection_action_bar.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/data/offline/bundled_wallpapers.dart';
import 'package:Prism/data/share/create_dynamic_link.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/creator_walls/data/creator_wall_unlocks.dart';
import 'package:Prism/features/creator_walls/views/widgets/creator_wall_gate.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_pin_toggle.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_tile_image.dart';
import 'package:Prism/features/library/data/favourites_export.dart';
import 'package:Prism/features/library/views/widgets/library_toolbar.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';

String _sourceLabel(AppLocalizations l10n, WallpaperSource source) => switch (source) {
  WallpaperSource.prism => 'Prism',
  WallpaperSource.wallhaven => 'Wallhaven',
  WallpaperSource.pexels => 'Pexels',
  WallpaperSource.downloaded => l10n.wallpaperDownloadsTitle,
  WallpaperSource.unknown => l10n.wallpaperOtherSource,
};

String _sortLabel(AppLocalizations l10n, FavouriteSort sort) => switch (sort) {
  FavouriteSort.recentlyAdded => l10n.wallpaperFavouriteSortRecentlyAdded,
  FavouriteSort.oldest => l10n.wallpaperFavouriteSortOldest,
  FavouriteSort.source => l10n.wallpaperFavouriteSortSource,
};

const List<WallpaperSource> _filterSources = <WallpaperSource>[
  WallpaperSource.prism,
  WallpaperSource.wallhaven,
  WallpaperSource.pexels,
];

enum _FavouritesMenuAction { select, export, clearAll }

bool _isExternalSource(WallpaperSource source) =>
    source == WallpaperSource.wallhaven || source == WallpaperSource.pexels;

/// The search field shows from this many favourites. A shorter list is quicker to scan than to search.
const int favouriteSearchThreshold = 12;

class FavouriteGrid extends StatefulWidget {
  const FavouriteGrid({super.key});

  @override
  State<FavouriteGrid> createState() => _FavouriteGridState();
}

class _FavouriteGridState extends State<FavouriteGrid> {
  final ScrollMilestoneTracker _scrollMilestoneTracker = ScrollMilestoneTracker();
  final ContentLoadTracker _contentLoadTracker = ContentLoadTracker();
  late final TextEditingController _searchController;
  bool _selecting = false;
  final ValueNotifier<Set<String>> _selectionNotifier = ValueNotifier<Set<String>>(const <String>{});
  Set<String> get _selected => _selectionNotifier.value;
  final Set<String> _unavailable = <String>{};

  /// A guest closes the sign-in banner once per app session.
  static bool _guestBannerDismissed = false;
  Future<void>? _favouritesLoad;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: context.read<FavouriteWallsBloc>().state.query);
    _contentLoadTracker.start();
    _loadFavourites();
  }

  void _loadFavourites() {
    if (!mounted) return;
    _favouritesLoad ??= context.favouriteWallsAdapter(listen: false).getDataBase().whenComplete(() {
      _favouritesLoad = null;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _selectionNotifier.dispose();
    super.dispose();
  }

  Future<void> refreshList() async {
    _contentLoadTracker.start();
    _scrollMilestoneTracker.reset();
    await context.favouriteWallsAdapter(listen: false).getDataBase(forceRefresh: true);
  }

  void _enterSelection() {
    if (!mounted || _selecting) return;
    _selectionNotifier.value = const <String>{};
    setState(() => _selecting = true);
  }

  void _exitSelection() {
    // A remove can end after the grid is gone, and the selection is disposed with it.
    if (!mounted) return;
    _selectionNotifier.value = const <String>{};
    if (!_selecting) return;
    setState(() => _selecting = false);
  }

  /// A set can end after the user picked other walls, so it closes only the selection it started from.
  void _exitSelectionOf(Set<String> selection) {
    if (mounted && setEquals(_selectionNotifier.value, selection)) _exitSelection();
  }

  void _toggleSelected(FavouriteWallEntity wall) {
    PrismHaptics.tap();
    final Set<String> next = Set<String>.of(_selectionNotifier.value);
    if (!next.remove(wall.key)) next.add(wall.key);
    _selectionNotifier.value = Set<String>.unmodifiable(next);
    if (!_selecting && mounted) {
      setState(() => _selecting = true);
    }
  }

  String _wallHeroTag(FavouriteWallEntity wall) => prismHeroTag(this, 0, '${wall.source.name}:${wall.id}');

  void _openWall(BuildContext grid, List<FavouriteWallEntity> walls, int index) {
    final FavouriteWallEntity wall = walls[index];
    if (wall is LegacyFavouriteWall) {
      toasts.info(context.l10n.wallpaperFavouriteUnavailableLegacy);
      return;
    }
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.favouriteWallsGrid,
          action: AnalyticsActionValue.tileOpened,
          sourceContext: 'favourite_walls_grid_tile',
          itemType: ItemTypeValue.wallpaper,
          itemId: wall.id,
          index: index,
        ),
      ),
    );
    context.router.push(
      WallpaperDetailRoute(
        entity: wall.toFeedItem(),
        analyticsSurface: AnalyticsSurfaceValue.favouriteWallpaperView,
        heroTag: _wallHeroTag(wall),
        feed: WallpaperFeed(
          grid: grid,
          indexInGrid: (item) {
            final List<FavouriteWallEntity> currentWalls = context.read<FavouriteWallsBloc>().state.visibleItems;
            return currentWalls.indexWhere((candidate) => candidate.id == item.id && candidate.source == item.source);
          },
          tiles: [
            for (final (i, w) in walls.indexed)
              if (w is! LegacyFavouriteWall) (item: w.toFeedItem(), index: i, heroTag: _wallHeroTag(w)),
          ],
        ),
      ),
    );
  }

  List<FavouriteWallEntity> _selectedWalls(List<FavouriteWallEntity> all, [Set<String>? selection]) {
    final Set<String> active = selection ?? _selected;
    if (active.isEmpty) return const <FavouriteWallEntity>[];
    final Map<String, FavouriteWallEntity> byId = <String, FavouriteWallEntity>{for (final wall in all) wall.key: wall};
    return active.map((id) => byId[id]).whereType<FavouriteWallEntity>().toList(growable: false);
  }

  Future<void> _removeSelected(List<FavouriteWallEntity> all) async {
    final List<FavouriteWallEntity> walls = _selectedWalls(all);
    if (walls.isEmpty) return;
    await _removeWalls(walls);
  }

  void _showUndo(
    ScaffoldMessengerState messenger,
    String message,
    Future<bool> Function() undo, {
    required String ownerUserId,
  }) {
    final AppLocalizations l10n = context.l10n;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: l10n.notifUndo,
            onPressed: () async {
              if (app_state.prismUser.id != ownerUserId) return;
              unawaited(analytics.track(const FavouritesActionEvent(action: 'undo_tapped')));
              if (!await undo()) toasts.error(l10n.wallpaperFavouriteRestoreError);
            },
          ),
        ),
      );
  }

  Future<void> _removeWalls(List<FavouriteWallEntity> walls, {bool playTapHaptic = true}) async {
    final String userId = app_state.prismUser.id;
    final FavouriteWallsAdapter adapter = context.favouriteWallsAdapter(listen: false);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final AppLocalizations l10n = context.l10n;
    if (playTapHaptic) PrismHaptics.tap();
    final bool removed = await adapter.removeWalls(walls.map((wall) => wall.key).toList(growable: false));
    if (!removed) {
      toasts.error(l10n.wallpaperFavouriteRemoveError);
      return;
    }
    unawaited(analytics.track(FavouritesActionEvent(action: 'bulk_removed', count: walls.length)));
    _exitSelection();
    if (!mounted || app_state.prismUser.id != userId) return;
    _showUndo(
      messenger,
      walls.length == 1 ? l10n.wallpaperFavouriteRemovedOne : l10n.wallpaperFavouriteRemovedMany(walls.length),
      () => adapter.restoreWalls(walls),
      ownerUserId: userId,
    );
  }

  Future<void> _clearAll(List<FavouriteWallEntity> all) async {
    if (all.isEmpty) return;
    final String userId = app_state.prismUser.id;
    final bool guest = userId.isEmpty;
    final bool confirmed = await showPrismConfirm(
      context,
      title: all.length == 1
          ? context.l10n.wallpaperFavouriteClearOneTitle
          : context.l10n.wallpaperFavouriteClearManyTitle(all.length),
      message: guest
          ? context.l10n.wallpaperFavouriteClearDeviceMessage
          : context.l10n.wallpaperFavouriteClearAccountMessage,
      confirmLabel: context.l10n.wallpaperFavouriteClearAll,
      destructive: true,
    );
    if (!confirmed) {
      unawaited(analytics.track(FavouritesActionEvent(action: 'clear_all_cancelled', count: all.length)));
      return;
    }
    if (!mounted || app_state.prismUser.id != userId) return;
    final FavouriteWallsAdapter adapter = context.favouriteWallsAdapter(listen: false);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final List<FavouriteWallEntity> before = List<FavouriteWallEntity>.of(all);
    final AppLocalizations l10n = context.l10n;
    PrismHaptics.tap();
    _exitSelection();
    if (!await adapter.deleteData()) {
      toasts.error(l10n.wallpaperFavouriteClearError);
      return;
    }
    unawaited(analytics.track(FavouritesActionEvent(action: 'clear_all_confirmed', count: before.length)));
    if (!mounted || app_state.prismUser.id != userId) return;
    _showUndo(
      messenger,
      before.length == 1 ? l10n.wallpaperFavouriteClearedOne : l10n.wallpaperFavouriteClearedMany(before.length),
      () => adapter.restoreWalls(before),
      ownerUserId: userId,
    );
  }

  Future<void> _export(List<FavouriteWallEntity> all) async {
    if (all.isEmpty) {
      toasts.info(context.l10n.wallpaperFavouriteExportEmpty);
      return;
    }
    final String userId = app_state.prismUser.id;
    PrismHaptics.tap();
    final RenderObject? box = context.findRenderObject();
    final Rect origin = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : Rect.zero;
    try {
      final file = await writeFavouritesExportFile(all);
      if (!mounted || app_state.prismUser.id != userId) return;
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          sharePositionOrigin: origin.isEmpty ? const Rect.fromLTWH(1, 1, 1, 1) : origin,
        ),
      );
      unawaited(analytics.track(FavouritesExportedEvent(count: all.length)));
    } catch (error, stackTrace) {
      logger.e('Could not export favourites', error: error, stackTrace: stackTrace, tag: favouritesExportSourceTag);
      toasts.error(context.l10n.wallpaperFavouriteExportError);
    }
  }

  void _markUnavailable(String id) {
    if (_unavailable.contains(id) || !mounted) return;
    setState(() => _unavailable.add(id));
  }

  Widget _guestBanner(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(PrismWallGrid.margin, 0, PrismWallGrid.margin, PrismSpace.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(PrismRadius.md),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.xxs, PrismSpace.xxs, PrismSpace.xxs),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(context.l10n.wallpaperFavouriteGuestPrompt, style: PrismTextStyles.body(context))),
              PrismButton(
                label: context.l10n.wallpaperSignIn,
                variant: PrismButtonVariant.ghost,
                size: PrismButtonSize.compact,
                onPressed: () async {
                  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
                  if (await requireSignedInAction(context) && mounted) {
                    messenger?.hideCurrentSnackBar();
                    _loadFavourites();
                    setState(() {});
                  }
                },
              ),
              PrismIconButton(
                icon: Icons.close_rounded,
                tooltip: context.l10n.wallpaperDismiss,
                onPressed: () {
                  unawaited(analytics.track(const FavouritesActionEvent(action: 'guest_banner_dismissed')));
                  setState(() => _guestBannerDismissed = true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareSelected(List<FavouriteWallEntity> all) async {
    final List<FavouriteWallEntity> walls = _selectedWalls(all);
    if (walls.isEmpty) return;
    final String userId = app_state.prismUser.id;
    PrismHaptics.tap();
    try {
      final FavouriteWallEntity first = walls.first;
      String? link;
      if (walls.length == 1 && first is! LegacyFavouriteWall) {
        link = await createDynamicLink(
          first.id,
          first.source,
          _isExternalSource(first.source) ? first.fullUrl : null,
          first.thumbnailUrl,
          l10n: context.l10n,
          core: first.toFeedItem().wallpaperCore,
        );
      }
      if (!mounted || app_state.prismUser.id != userId) return;
      final String text =
          link ??
          walls
              .map(
                (wall) => _isExternalSource(wall.source)
                    ? wall.fullUrl
                    : canonicalWallpaperLink(id: wall.id, source: wall.source, url: null, thumbUrl: wall.thumbnailUrl),
              )
              .where((url) => url.isNotEmpty)
              .join('\n');
      if (text.isEmpty) return;
      final ShareResult result = await ShareService.shareText(text: text, context: context);
      if (result.status == ShareResultStatus.dismissed) return;
      unawaited(analytics.track(FavouritesActionEvent(action: 'bulk_shared', count: walls.length)));
    } catch (error, stackTrace) {
      logger.e('Could not share favourites', error: error, stackTrace: stackTrace);
      toasts.error(context.l10n.wallpaperFavouriteShareError);
    }
  }

  /// Lets a short state scroll, so pull to refresh still works on it.
  Widget _pullable(Widget child) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(child: child),
      ),
    ),
  );

  Future<void> _openViewSheet() {
    final FavouriteWallsBloc bloc = context.read<FavouriteWallsBloc>();
    unawaited(analytics.track(const FavouritesActionEvent(action: 'sort_sheet_opened')));
    return showPrismSheet<void>(
      context,
      routeName: 'favourite_view_sheet',
      builder: (sheetContext) => BlocBuilder<FavouriteWallsBloc, FavouriteWallsState>(
        bloc: bloc,
        builder: (sheetContext, state) {
          final AppLocalizations l10n = sheetContext.l10n;
          final bool changed = state.sort != FavouriteSort.recentlyAdded || state.sourceFilter != null;
          void source(WallpaperSource? value) {
            unawaited(analytics.track(FavouritesActionEvent(action: 'source_filtered', detail: value?.name ?? 'all')));
            bloc.add(FavouriteWallsEvent.sourceFilterChanged(source: value));
          }

          return PrismSheetBody(
            title: l10n.wallpaperFavouriteSortAndFilter,
            trailingAction: PrismSheetAction(
              label: l10n.wallpaperReset,
              onTap: changed
                  ? () {
                      unawaited(analytics.track(const FavouritesActionEvent(action: 'filters_reset')));
                      bloc
                        ..add(const FavouriteWallsEvent.sortChanged(sort: FavouriteSort.recentlyAdded))
                        ..add(const FavouriteWallsEvent.sourceFilterChanged());
                    }
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrismSectionHeader(
                  title: l10n.wallpaperFavouriteSortBy,
                  small: true,
                  padding: const EdgeInsets.only(bottom: PrismSpace.xs),
                ),
                Wrap(
                  spacing: PrismSpace.xs,
                  runSpacing: PrismSpace.xs,
                  children: <Widget>[
                    for (final FavouriteSort sort in FavouriteSort.values)
                      PrismChip(
                        label: _sortLabel(l10n, sort),
                        selected: state.sort == sort,
                        onTap: () {
                          unawaited(analytics.track(FavouritesActionEvent(action: 'sort_changed', detail: sort.name)));
                          bloc.add(FavouriteWallsEvent.sortChanged(sort: sort));
                        },
                      ),
                  ],
                ),
                PrismSectionHeader(
                  title: l10n.wallpaperFavouriteFilterSource,
                  small: true,
                  padding: const EdgeInsets.only(top: PrismSpace.lg, bottom: PrismSpace.xs),
                ),
                Wrap(
                  spacing: PrismSpace.xs,
                  runSpacing: PrismSpace.xs,
                  children: <Widget>[
                    PrismChip(
                      label: l10n.wallpaperAll,
                      selected: state.sourceFilter == null,
                      onTap: () => source(null),
                    ),
                    for (final WallpaperSource value in _filterSources)
                      PrismChip(
                        label: _sourceLabel(l10n, value),
                        selected: state.sourceFilter == value,
                        onTap: () => source(value),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _toolbar(BuildContext context, FavouriteWallsState state) {
    final FavouriteWallsBloc bloc = context.read<FavouriteWallsBloc>();
    final AppLocalizations l10n = context.l10n;
    final bool showSearch = state.items.length >= favouriteSearchThreshold || state.query.isNotEmpty;
    final bool viewChanged = state.sort != FavouriteSort.recentlyAdded || state.sourceFilter != null;
    return LibraryToolbar(
      leading: showSearch
          ? PrismTextField(
              controller: _searchController,
              hint: l10n.wallpaperFavouriteSearchCountHint(state.items.length),
              prefixIcon: Icons.search_rounded,
              textInputAction: TextInputAction.search,
              onChanged: (value) => bloc.add(FavouriteWallsEvent.queryChanged(query: value)),
              suffix: state.query.isEmpty
                  ? null
                  : PrismIconButton(
                      icon: Icons.close_rounded,
                      tooltip: l10n.wallpaperClearSearch,
                      onPressed: () {
                        _searchController.clear();
                        bloc.add(const FavouriteWallsEvent.queryChanged(query: ''));
                      },
                    ),
            )
          : Padding(
              padding: const EdgeInsetsDirectional.only(start: PrismSpace.page - PrismWallGrid.margin),
              child: Text(l10n.wallpaperFavouriteCount(state.items.length), style: PrismTextStyles.caption(context)),
            ),
      actions: <Widget>[
        Badge(
          isLabelVisible: viewChanged,
          smallSize: 8,
          backgroundColor: Theme.of(context).colorScheme.primary,
          offset: const Offset(-8, 8),
          child: PrismIconButton(
            icon: Icons.tune_rounded,
            tooltip: l10n.wallpaperFavouriteSortAndFilter,
            onPressed: () => unawaited(_openViewSheet()),
          ),
        ),
        PopupMenuButton<_FavouritesMenuAction>(
          tooltip: l10n.wallpaperFavouriteMoreActions,
          icon: const Icon(Icons.more_vert_rounded),
          onSelected: (action) => switch (action) {
            _FavouritesMenuAction.select => _enterSelection(),
            _FavouritesMenuAction.export => unawaited(_export(state.items)),
            _FavouritesMenuAction.clearAll => unawaited(_clearAll(state.items)),
          },
          itemBuilder: (context) => <PopupMenuEntry<_FavouritesMenuAction>>[
            PopupMenuItem<_FavouritesMenuAction>(
              value: _FavouritesMenuAction.select,
              child: Text(MaterialLocalizations.of(context).keyboardKeySelect),
            ),
            PopupMenuItem<_FavouritesMenuAction>(
              value: _FavouritesMenuAction.export,
              child: Text(l10n.wallpaperFavouriteExport),
            ),
            PopupMenuItem<_FavouritesMenuAction>(
              value: _FavouritesMenuAction.clearAll,
              child: Text(l10n.wallpaperFavouriteClearAll),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, List<FavouriteWallEntity> walls, int index, int decodeHeight) {
    final FavouriteWallEntity wall = walls[index];
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return KeyedSubtree(
      key: ValueKey<String>(wall.key),
      child: wall is LegacyFavouriteWall || _selecting
          ? _tileImage(context, walls, index, wall, cs, dark, decodeHeight)
          : WallpaperQuickActionRegion(
              item: wall.toFeedItem(),
              surface: AnalyticsSurfaceValue.favouriteWallsGrid,
              readIsPinned: () => isFavouritePinned(context, wall.key),
              onTogglePin: () => toggleFavouritePin(
                context,
                wall.key,
                pin: !isFavouritePinned(context, wall.key),
                surface: FavouritePinSurfaceValue.library,
              ),
              child: _tileImage(context, walls, index, wall, cs, dark, decodeHeight),
            ),
    );
  }

  Widget _tileImage(
    BuildContext context,
    List<FavouriteWallEntity> walls,
    int index,
    FavouriteWallEntity wall,
    ColorScheme cs,
    bool dark,
    int decodeHeight,
  ) {
    final Widget baseImage = FavouriteTileImage(
      thumbnailUrl: wall.thumbnailUrl,
      fullUrl: wall.fullUrl,
      memCacheHeight: decodeHeight,
      allowFullUrlFallback:
          _isExternalSource(wall.source) ||
          wall.fullUrl.startsWith('/') ||
          Uri.tryParse(wall.fullUrl)?.scheme == 'file' ||
          BundledWallpapers.isStarterIdentity(wall.id, wall.source),
      heroTag: _wallHeroTag(wall),
      onUnavailable: () => _markUnavailable(wall.id),
    );
    return _SelectableTile(
      selectionListenable: _selectionNotifier,
      wallKey: wall.key,
      child: baseImage,
      builder: (BuildContext context, bool isSelected, Widget imageChild) => PressScale(
        scale: 0.97,
        child: Semantics(
          button: true,
          image: true,
          selected: isSelected,
          label: wallpaperSemanticLabel(wall.authorName, context.l10n),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_selecting) {
                _toggleSelected(wall);
                return;
              }
              PrismHaptics.tap();
              _openWall(context, walls, index);
            },
            onLongPress: _selecting || wall is LegacyFavouriteWall ? () => _toggleSelected(wall) : null,
            child: ClipRRect(
              borderRadius: PrismWallGrid.tileRadius,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  imageChild,
                  if (wall is LegacyFavouriteWall)
                    IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: 0.4))),
                  if (wall is PrismFavouriteWall && !_unavailable.contains(wall.id))
                    ?stackTags(<Widget?>[
                      depthTagFor(wall.wallpaper.depthTier),
                      spatialTagFor(wall.wallpaper.spatial?.tier),
                    ]),
                  // A guest's favourites never sync, and the guest banner already says so.
                  if (wall.syncStatus != FavouriteSyncStatus.synced && app_state.prismUser.id.isNotEmpty)
                    Positioned(
                      left: PrismSpace.xs,
                      top: PrismSpace.xs,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(PrismSpace.xs),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xs, vertical: 3),
                          child: Text(
                            wall.syncStatus == FavouriteSyncStatus.pending
                                ? context.l10n.wallpaperFavouriteWaitingSync
                                : context.l10n.wallpaperFavouriteNotSynced,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      ),
                    ),
                  if (wall.pinned && !isSelected)
                    PositionedDirectional(
                      end: PrismSpace.xs,
                      top: PrismSpace.xs,
                      child: Semantics(
                        label: context.l10n.favouritePinnedBadge,
                        child: ExcludeSemantics(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh.withValues(alpha: 0.94),
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(PrismSpace.xxs + 1),
                              child: Icon(Icons.push_pin_rounded, size: 14, color: cs.onSurface),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // A pure white or black hairline keeps dark images from melting into the page.
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: PrismWallGrid.tileRadius,
                        border: Border.all(color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.08)),
                      ),
                    ),
                  ),
                  if (isSelected)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.25),
                          borderRadius: PrismWallGrid.tileRadius,
                          border: Border.all(color: cs.primary, width: 3),
                        ),
                        child: Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(PrismSpace.xs),
                            child: CircleAvatar(
                              radius: 12,
                              backgroundColor: cs.primary,
                              child: Icon(Icons.check_rounded, size: 16, color: cs.onPrimary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_unavailable.contains(wall.id) && !isSelected)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: PrismSpace.xs,
                      child: Center(
                        child: PrismButton(
                          label: context.l10n.wallpaperFavouriteRemove,
                          variant: PrismButtonVariant.danger,
                          size: PrismButtonSize.compact,
                          onPressed: () => unawaited(_removeWalls(<FavouriteWallEntity>[wall], playTapHaptic: false)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, FavouriteWallsState state, bool loaded) {
    final List<FavouriteWallEntity> walls = state.visibleItems;
    if (!loaded) {
      if (state.status == LoadStatus.initial && app_state.prismUser.id.isEmpty) {
        return _pullable(SignInPrompt(feature: context.l10n.wallpaperAutoRotateNounFavourites));
      }
      return const LoadingCards();
    }
    if (state.items.isEmpty) {
      return _pullable(
        state.status == LoadStatus.failure
            ? GlintState(
                kind: GlintStateKind.error,
                title: context.l10n.wallpaperFavouriteLoadError,
                body: context.l10n.wallpaperCheckConnection,
                actionLabel: context.l10n.wallpaperTryAgain,
                onAction: () => unawaited(refreshList()),
              )
            : GlintState(
                kind: GlintStateKind.empty,
                title: context.l10n.wallpaperFavouriteEmptyTitle,
                body: context.l10n.wallpaperFavouriteEmptyBody,
                actionLabel: context.l10n.wallpaperBrowseWallpapers,
                onAction: () =>
                    context.router.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()])),
              ),
      );
    }
    if (walls.isEmpty) {
      return _pullable(
        GlintState(
          kind: GlintStateKind.empty,
          title: context.l10n.wallpaperFavouriteNoMatch,
          body: context.l10n.wallpaperFavouriteTryDifferent,
          actionLabel: context.l10n.wallpaperClearFilters,
          onAction: () {
            _searchController.clear();
            context.read<FavouriteWallsBloc>()
              ..add(const FavouriteWallsEvent.queryChanged(query: ''))
              ..add(const FavouriteWallsEvent.sourceFilterChanged());
          },
        ),
      );
    }
    final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: PrismWallGrid.columns(context));
    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification notification) {
        _scrollMilestoneTracker.onScroll(
          metrics: notification.metrics,
          itemCount: walls.length,
          onMilestoneReached: (depth, {required int itemCount}) async {
            await analytics.track(
              ScrollMilestoneReachedEvent(
                surface: AnalyticsSurfaceValue.favouriteWallsGrid,
                listName: ScrollListNameValue.favouriteWallsGrid,
                depth: depth,
                sourceContext: 'favourite_walls_grid_scroll',
                itemCount: itemCount,
              ),
            );
          },
        );
        return false;
      },
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: const ScrollCacheExtent.viewport(1.5),
        padding: PrismWallGrid.padding.copyWith(
          top: PrismSpace.xxs,
          bottom: MediaQuery.paddingOf(context).bottom + PrismSpace.md,
        ),
        itemCount: walls.length,
        gridDelegate: PrismWallGrid.delegate(context),
        itemBuilder: (context, index) => _tile(context, walls, index, decodeHeight),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FavouriteWallsBloc, FavouriteWallsState>(
      listenWhen: (previous, current) =>
          previous.status != LoadStatus.failure && current.status == LoadStatus.failure && current.items.isNotEmpty,
      listener: (context, state) => toasts.info(context.l10n.wallpaperFavouriteRefreshFallback),
      builder: (context, state) {
        final String userId = app_state.prismUser.id;
        // Until the bloc reloads for a new account (or guest), it still holds the previous owner's items.
        final bool otherAccount = state.userId != userId;
        if (otherAccount || (state.status == LoadStatus.initial && userId.isNotEmpty)) {
          scheduleMicrotask(_loadFavourites);
        }
        final bool loaded =
            !otherAccount &&
            state.status != LoadStatus.initial &&
            (state.status != LoadStatus.loading || state.items.isNotEmpty);
        if (loaded) {
          _contentLoadTracker.success(
            itemCount: state.items.length,
            onSuccess: ({required int loadTimeMs, int? itemCount}) async {
              await analytics.track(
                SurfaceContentLoadedEvent(
                  surface: AnalyticsSurfaceValue.favouriteWallsGrid,
                  result: (itemCount ?? 0) > 0 ? EventResultValue.success : EventResultValue.empty,
                  loadTimeMs: loadTimeMs,
                  sourceContext: 'favourite_walls_grid_initial',
                  itemCount: itemCount,
                ),
              );
            },
          );
        }
        final bool selecting = !otherAccount && _selecting;
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _exitSelection();
          },
          child: Column(
            children: <Widget>[
              if (selecting)
                ValueListenableBuilder<Set<String>>(
                  valueListenable: _selectionNotifier,
                  builder: (BuildContext context, Set<String> selection, _) {
                    final List<FavouriteWallEntity> selectedWalls = _selectedWalls(state.items, selection);
                    return SelectionHeader(
                      count: selectedWalls.length,
                      hint: selectedWalls.length > 1 && !hideSetWallpaperUi
                          ? context.l10n.wallpaperFavouriteSetUsesFirst
                          : null,
                      onCancel: _exitSelection,
                    );
                  },
                )
              else if (!otherAccount) ...<Widget>[
                if (userId.isEmpty && state.items.isNotEmpty && !_guestBannerDismissed) _guestBanner(context),
                if (state.items.isNotEmpty) _toolbar(context, state),
              ],
              Expanded(
                child: PrismRefresh(
                  onRefresh: () {
                    return refreshList();
                  },
                  child: _content(context, state, loaded),
                ),
              ),
              if (selecting)
                ValueListenableBuilder<Set<String>>(
                  valueListenable: _selectionNotifier,
                  builder: (BuildContext context, Set<String> selection, _) {
                    final List<FavouriteWallEntity> selectedWalls = _selectedWalls(state.items, selection);
                    if (selectedWalls.isEmpty) return const SizedBox.shrink();
                    final PrismWallpaper? pricedCreatorWall = switch (selectedWalls.first) {
                      PrismFavouriteWall(:final wallpaper) when wallpaper.isCreatorPriced => wallpaper,
                      _ => null,
                    };
                    final bool isPremiumContent = switch (selectedWalls.first) {
                      PrismFavouriteWall(:final wallpaper) => isPremiumWall(
                        app_state.premiumCollections,
                        wallpaper.collections ?? const <String>[],
                      ),
                      _ => false,
                    };
                    Widget bar({required bool canSet, required bool owned}) => SelectionActionBar(
                      actions: <Widget>[
                        CircularMenuButton(
                          label: context.l10n.wallpaperFavouriteRemoveAction,
                          isLoading: false,
                          onTap: () => unawaited(_removeSelected(state.items)),
                          child: const Icon(Icons.delete_outline_rounded),
                        ),
                        if (!hideSetWallpaperUi && canSet)
                          SetWallpaperButton(
                            url: selectedWalls.first.fullUrl,
                            thumbnailUrl: selectedWalls.first.thumbnailUrl,
                            wallpaperId: selectedWalls.first.id,
                            wallpaperSource: selectedWalls.first.source,
                            onSet: () => _exitSelectionOf(selection),
                            entryPoint: 'favourites',
                            isPremiumContent: isPremiumContent,
                            owned: owned,
                          ),
                        CircularMenuButton(
                          label: context.l10n.wallpaperShare,
                          isLoading: false,
                          onTap: () => unawaited(_shareSelected(state.items)),
                          child: const Icon(Icons.ios_share_rounded),
                        ),
                      ],
                    );
                    if (pricedCreatorWall == null) return bar(canSet: true, owned: false);
                    return CreatorWallGate(
                      wall: pricedCreatorWall,
                      builder: (_, access) => bar(
                        canSet: !access.locked,
                        owned: access == CreatorWallAccess.owner || access == CreatorWallAccess.unlocked,
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Rebuilds a single grid tile only when its own membership in [selectionListenable] changes,
/// preserving [child] without rebuilding sibling tiles.
class _SelectableTile extends StatefulWidget {
  const _SelectableTile({
    required this.selectionListenable,
    required this.wallKey,
    required this.builder,
    required this.child,
  });

  final ValueListenable<Set<String>> selectionListenable;
  final String wallKey;
  final Widget Function(BuildContext context, bool isSelected, Widget child) builder;
  final Widget child;

  @override
  State<_SelectableTile> createState() => _SelectableTileState();
}

class _SelectableTileState extends State<_SelectableTile> {
  late bool _isSelected;

  @override
  void initState() {
    super.initState();
    _isSelected = widget.selectionListenable.value.contains(widget.wallKey);
    widget.selectionListenable.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(_SelectableTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionListenable != widget.selectionListenable) {
      oldWidget.selectionListenable.removeListener(_onSelectionChanged);
      widget.selectionListenable.addListener(_onSelectionChanged);
    }
    _isSelected = widget.selectionListenable.value.contains(widget.wallKey);
  }

  @override
  void dispose() {
    widget.selectionListenable.removeListener(_onSelectionChanged);
    super.dispose();
  }

  void _onSelectionChanged() {
    final bool next = widget.selectionListenable.value.contains(widget.wallKey);
    if (next != _isSelected) {
      setState(() => _isSelected = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _isSelected, widget.child);
}
