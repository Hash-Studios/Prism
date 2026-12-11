import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/favourite_walls/views/widgets/fav_grid.dart';
import 'package:Prism/features/folders/folders.dart';
import 'package:Prism/features/library/views/widgets/offline_chip.dart';
import 'package:Prism/features/wallpaper_detail/views/pages/download_screen.dart';
import 'package:Prism/features/wallpaper_history/biz/bloc/wallpaper_history_bloc.j.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/data/wallpaper_history_store.dart';
import 'package:Prism/features/wallpaper_history/views/widgets/wallpaper_history_list.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/theme.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum LibraryTab {
  favourites,
  folders,
  downloads,
  history;

  String label(AppLocalizations l10n) => switch (this) {
    LibraryTab.favourites => l10n.wallpaperLibraryFavourites,
    LibraryTab.folders => l10n.foldersTitle,
    LibraryTab.downloads => l10n.wallpaperLibraryDownloads,
    LibraryTab.history => l10n.wallpaperLibraryHistory,
  };
}

/// Favourites, Folders, Downloads and History in one place.
@RoutePage()
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.initialTab = LibraryTab.favourites});

  final LibraryTab initialTab;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with SingleTickerProviderStateMixin {
  final List<LibraryTab> _tabs = LibraryTab.values;
  late final TabController _controller;
  WallpaperHistoryBloc? _history;
  bool _historyStarted = false;
  (int, int, int)? _historyRevisions;
  Object? _tabRequest;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabRequest = _routeTabRequest;
    _lastIndex = _indexOf(widget.initialTab);
    _controller = TabController(length: _tabs.length, vsync: this, initialIndex: _lastIndex)
      ..addListener(_onTabChanged);
    if (_currentTab == LibraryTab.history) _ensureHistoryStarted();
    _trackView();
  }

  int _indexOf(LibraryTab tab) => _tabs.indexOf(tab).clamp(0, _tabs.length - 1);

  LibraryTab get _currentTab => _tabs[_controller.index];

  (int, int, int)? _readHistoryRevisions() {
    if (!getIt.isRegistered<WallpaperHistoryStore>() ||
        !getIt.isRegistered<SyncedHistoryStore>() ||
        !getIt.isRegistered<RecentlyViewedStore>()) {
      return null;
    }
    return (
      getIt<WallpaperHistoryStore>().revision,
      getIt<SyncedHistoryStore>().revision,
      getIt<RecentlyViewedStore>().revision,
    );
  }

  WallpaperHistoryBloc _ensureHistoryBloc() => _history ??= getIt<WallpaperHistoryBloc>();

  void _ensureHistoryStarted() {
    final WallpaperHistoryBloc bloc = _ensureHistoryBloc();
    final (int, int, int)? revisions = _readHistoryRevisions();
    if (_historyStarted && revisions != null && revisions == _historyRevisions) return;
    _historyStarted = true;
    _historyRevisions = revisions;
    bloc.add(const WallpaperHistoryEvent.started());
  }

  void _onTabChanged() {
    if (_controller.indexIsChanging || _controller.index == _lastIndex) return;
    _lastIndex = _controller.index;
    if (_currentTab == LibraryTab.history) _ensureHistoryStarted();
    _trackView();
  }

  void _trackView() => unawaited(analytics.track(LibraryTabViewedEvent(tab: _tabs[_lastIndex].name)));

  @override
  void didUpdateWidget(covariant LibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Object? request = _routeTabRequest;
    final bool newRequest = !identical(_tabRequest, request);
    _tabRequest = request;
    if (oldWidget.initialTab == widget.initialTab && !newRequest) return;
    _controller.index = _indexOf(widget.initialTab);
    if (_currentTab == LibraryTab.history) _ensureHistoryStarted();
  }

  // Typed navigation creates fresh args even for the same tab; rebuilds and push/pop retain them.
  Object? get _routeTabRequest => context.findAncestorWidgetOfExactType<RouteDataScope>()?.routeData.args;

  @override
  void dispose() {
    _controller
      ..removeListener(_onTabChanged)
      ..dispose();
    final WallpaperHistoryBloc? history = _history;
    if (history != null) unawaited(history.close());
    super.dispose();
  }

  Widget _body(LibraryTab tab) => switch (tab) {
    LibraryTab.favourites => const FavouriteGrid(),
    LibraryTab.folders => const FoldersGrid(),
    LibraryTab.downloads => const DownloadsBody(),
    // Defer creating & starting WallpaperHistoryBloc until TabBarView actually mounts the History page.
    LibraryTab.history => Builder(builder: (_) => _buildHistoryTab()),
  };

  Widget _buildHistoryTab() {
    if (!_historyStarted) _ensureHistoryStarted();
    return BlocProvider<WallpaperHistoryBloc>.value(value: _ensureHistoryBloc(), child: const WallpaperHistoryList());
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final Color accent = prismReadableAccent(theme);
    final TextStyle label = PrismTextStyles.rowTitle(context);
    return PrismPage(
      title: context.l10n.wallpaperLibraryTitle,
      maxContentWidth: double.infinity,
      actions: const <Widget>[OfflineChip()],
      headerBottom: _ClampedTabBar(
        TabBar(
          controller: _controller,
          onTap: (_) => PrismHaptics.selection(),
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xs),
          labelPadding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm),
          labelColor: accent,
          unselectedLabelColor: prismSoftInk(theme),
          labelStyle: label,
          unselectedLabelStyle: label,
          indicator: UnderlineTabIndicator(
            borderSide: BorderSide(color: accent, width: 3),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: cs.onSurface.withValues(alpha: 0.08),
          tabs: <Widget>[for (final LibraryTab tab in _tabs) Tab(text: tab.label(context.l10n))],
        ),
      ),
      body: TabBarView(
        controller: _controller,
        children: <Widget>[for (final LibraryTab tab in _tabs) _KeepAlive(child: _body(tab))],
      ),
    );
  }
}

class _ClampedTabBar extends StatelessWidget implements PreferredSizeWidget {
  const _ClampedTabBar(this.tabBar);

  final TabBar tabBar;

  @override
  Size get preferredSize => tabBar.preferredSize;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: tabBar);
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
