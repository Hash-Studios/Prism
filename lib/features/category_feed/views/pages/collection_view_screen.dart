import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/utils/string_extensions.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/home/refreshable_glint_state.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/data/categories/category_cover.dart';
import 'package:Prism/data/categories/category_definition.dart';
import 'package:Prism/data/collections/provider/collections_without_provider.dart' as c_data;
import 'package:Prism/features/category_feed/biz/bloc/category_feed_bloc.j.dart';
import 'package:Prism/features/category_feed/domain/entities/category_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/collections_view_grid.dart';
import 'package:Prism/features/category_feed/views/widgets/pexels_grid.dart';
import 'package:Prism/features/category_feed/views/widgets/wallhaven_grid.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_grid.dart';
import 'package:Prism/features/followed_topics/domain/entities/followed_topic.dart';
import 'package:Prism/features/followed_topics/views/widgets/topic_follow_button.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

@RoutePage()
class CollectionViewScreen extends StatefulWidget {
  const CollectionViewScreen({super.key, required this.collectionName});

  final String collectionName;

  @override
  State<CollectionViewScreen> createState() => _CollectionViewScreenState();
}

class _CollectionViewScreenState extends State<CollectionViewScreen> {
  late Future<void> _collectionFuture = c_data.getCollectionWithName(widget.collectionName);
  late final LifecycleDwellSession _dwell = LifecycleDwellSession(onLifecycle: _onDwellLifecycle);
  final Stopwatch _collectionLoadWatch = Stopwatch();
  bool _collectionLoadTracked = false;
  int _itemsOpened = 0;
  int? _ttfoMs;
  bool _isVisible = false;

  bool get _isCategoryView => widget.collectionName.startsWith('category:');

  String get _decodedCategoryName => _decodedCategoryNameFor(widget.collectionName);

  String _decodedCategoryNameFor(String name) {
    final encoded = name.substring('category:'.length);
    return Uri.decodeComponent(encoded).trim();
  }

  String _entityIdFor(String name) => name.startsWith('category:') ? _decodedCategoryNameFor(name) : name;

  void _onDwellLifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_isVisible) return;
        if (_dwell.tracker.isActive) {
          _dwell.resume();
        } else {
          _itemsOpened = 0;
          _ttfoMs = null;
          _dwell.start();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _flushDwell(_entityIdFor(widget.collectionName));
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        _dwell.pause();
    }
  }

  void _recordItemOpened() {
    _ttfoMs ??= _dwell.elapsedMs;
    _itemsOpened++;
  }

  void _flushDwell(String entityId) {
    if (!_dwell.tracker.isActive) return;
    final int durationMs = _dwell.finish();
    final int itemsOpened = _itemsOpened;
    final int? ttfoMs = _ttfoMs;
    _itemsOpened = 0;
    _ttfoMs = null;
    if (durationMs <= 0 && itemsOpened == 0) return;
    unawaited(
      analytics.track(
        DiscoveryDwellEvent(
          surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
          durationMs: durationMs,
          itemsOpened: itemsOpened,
          timeToFirstOpenMs: ttfoMs,
          entityId: entityId,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _dwell.attach();
    if (_isCategoryView) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_selectCategory()));
    } else {
      _collectionLoadWatch.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _isVisible = visible;
    _dwell.setVisible(visible);
    if (visible && _dwell.isResumed && !_dwell.tracker.isActive) {
      _itemsOpened = 0;
      _ttfoMs = null;
      _dwell.start();
    }
  }

  @override
  void didUpdateWidget(CollectionViewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collectionName == widget.collectionName) return;
    _flushDwell(_entityIdFor(oldWidget.collectionName));
    if (_isVisible && _dwell.isResumed) {
      _dwell.start();
    }
    if (_isCategoryView) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_selectCategory()));
    } else {
      _collectionLoadTracked = false;
      _collectionLoadWatch
        ..reset()
        ..start();
      _collectionFuture = c_data.getCollectionWithName(widget.collectionName);
    }
  }

  @override
  void dispose() {
    _flushDwell(_entityIdFor(widget.collectionName));
    _dwell.dispose();
    super.dispose();
  }

  /// Selects this screen's category. When the category list is not loaded yet it is requested first.
  Future<void> _selectCategory() async {
    if (!mounted) {
      return;
    }
    final bloc = context.read<CategoryFeedBloc>();
    if (bloc.state.categories.isEmpty) {
      final loaded = bloc.stream.firstWhere(
        (state) => state.categories.isNotEmpty || state.status == LoadStatus.failure,
      );
      bloc.add(const CategoryFeedEvent.started());
      await loaded.timeout(const Duration(seconds: 15), onTimeout: () => bloc.state);
    }
    final categories = bloc.state.categories;
    if (!mounted || categories.isEmpty) {
      return;
    }
    final selected = categories.firstWhere(
      (category) => category.name.trim().toLowerCase() == _decodedCategoryName.toLowerCase(),
      orElse: () => categories.first,
    );
    final settled = bloc.stream.firstWhere((state) => state.status != LoadStatus.loading);
    bloc.add(CategoryFeedEvent.categorySelected(category: selected));
    await settled.timeout(const Duration(seconds: 30), onTimeout: () => bloc.state);
  }

  Future<void> _retryCollection() {
    _collectionLoadTracked = false;
    _collectionLoadWatch
      ..reset()
      ..start();
    setState(() {
      _collectionFuture = c_data.getCollectionWithName(widget.collectionName);
    });
    return _collectionFuture.catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final title = _isCategoryView
        ? categoryDisplayName(_decodedCategoryName, context.l10n)
        : widget.collectionName.inCaps;
    final FollowedTopic? topic = _isCategoryView ? FollowedTopic.category(_decodedCategoryName) : null;
    return PrismPage(
      maxContentWidth: double.infinity,
      title: title,
      actions: <Widget>[if (topic != null) TopicFollowButton(topic: topic)],
      body: _isCategoryView
          ? _CategoryFeedContent(
              categoryName: _decodedCategoryName,
              onRetry: _selectCategory,
              onItemOpened: _recordItemOpened,
            )
          : _buildCollectionContent(),
    );
  }

  Widget _buildCollectionContent() {
    return FutureBuilder<void>(
      future: _collectionFuture,
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _Settle(
            child: _coverLoading(_collectionCoverUrl(widget.collectionName), aspectRatio: _collectionTileAspect),
          );
        }
        if (snapshot.hasError) {
          if (!_collectionLoadTracked) {
            _collectionLoadTracked = true;
            final int loadMs = (_collectionLoadWatch..stop()).elapsedMilliseconds;
            unawaited(
              analytics.track(
                SurfaceContentLoadedEvent(
                  surface: AnalyticsSurfaceValue.homeCollectionsViewGrid,
                  result: EventResultValue.failure,
                  loadTimeMs: loadMs,
                  sourceContext: 'collection_view_load',
                  reason: AnalyticsReasonValue.error,
                ),
              ),
            );
          }
          return _Settle(
            child: RefreshableGlintState(
              kind: GlintStateKind.error,
              title: context.l10n.wallpaperCollectionLoadError,
              body: context.l10n.wallpaperCheckConnection,
              actionLabel: context.l10n.wallpaperTryAgain,
              onAction: () {
                unawaited(
                  analytics.track(
                    const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.homeCollectionsViewGrid, cta: 'retry'),
                  ),
                );
                unawaited(_retryCollection());
              },
              onRefresh: _retryCollection,
            ),
          );
        }
        return _Settle(
          child: CollectionViewGrid(
            onItemOpened: _recordItemOpened,
            requestElapsedMs: (_collectionLoadWatch..stop()).elapsedMilliseconds,
          ),
        );
      },
    );
  }
}

class _CategoryFeedContent extends StatelessWidget {
  const _CategoryFeedContent({required this.categoryName, required this.onRetry, required this.onItemOpened});

  final String categoryName;
  final Future<void> Function() onRetry;
  final VoidCallback onItemOpened;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CategoryFeedBloc, CategoryFeedState>(
      builder: (context, state) => _Settle(child: _content(context, state)),
    );
  }

  Widget _content(BuildContext context, CategoryFeedState state) {
    // The bloc is shared, so until it selects this category it still holds the previous one. A name that is
    // not in the list falls back to the first category, as `_selectCategory` does.
    final List<String> names = state.categories.map((category) => category.name.trim().toLowerCase()).toList();
    final String wanted = categoryName.toLowerCase();
    final String? expected = names.isEmpty ? null : (names.contains(wanted) ? wanted : names.first);
    final bool showsThisCategory = expected != null && state.selectedCategory?.name.trim().toLowerCase() == expected;
    if (!showsThisCategory && !(state.items.isEmpty && state.status == LoadStatus.failure)) {
      return _coverLoading(_categoryCoverUrl(state.categories, categoryName));
    }
    if (state.items.isEmpty && (state.status == LoadStatus.initial || state.status == LoadStatus.loading)) {
      return _coverLoading(_categoryCoverUrl(state.categories, categoryName));
    }
    if (state.items.isEmpty && state.status == LoadStatus.failure) {
      return RefreshableGlintState(
        kind: GlintStateKind.error,
        title: context.l10n.wallpaperFeedWallsLoadError,
        body: context.l10n.wallpaperCheckConnection,
        actionLabel: context.l10n.wallpaperTryAgain,
        onAction: () {
          unawaited(
            analytics.track(
              const FeedEmptyCtaTappedEvent(surface: AnalyticsSurfaceValue.homeCollectionsViewGrid, cta: 'retry'),
            ),
          );
          unawaited(onRetry());
        },
        onRefresh: onRetry,
      );
    }
    final source = state.selectedCategory?.source ?? WallpaperSource.prism;
    switch (source) {
      case WallpaperSource.wallhaven:
        return WallHavenGrid(onItemOpened: onItemOpened);
      case WallpaperSource.pexels:
        return PexelsGrid(onItemOpened: onItemOpened);
      case WallpaperSource.prism:
        return WallpaperGrid(
          desktopDownload: state.selectedCategory?.searchType == CategorySearchType.desktop,
          onItemOpened: onItemOpened,
        );
      case WallpaperSource.downloaded:
      case WallpaperSource.unknown:
        return WallpaperGrid(onItemOpened: onItemOpened);
    }
  }
}

String _collectionCoverUrl(String name) {
  // The Collections tab opens a collection by its lowercased name, while the index keeps the name as written.
  final String wanted = name.trim().toLowerCase();
  for (final Map<String, dynamic> collection in c_data.collections) {
    if (collection['name']?.toString().trim().toLowerCase() == wanted) {
      final String thumb1 = collection['thumb1']?.toString().trim() ?? '';
      return thumb1.isNotEmpty ? thumb1 : collection['thumb2']?.toString().trim() ?? '';
    }
  }
  return '';
}

String _categoryCoverUrl(List<CategoryEntity> categories, String name) {
  for (final CategoryEntity category in categories) {
    if (category.name.trim().toLowerCase() == name.toLowerCase()) {
      return category.image.trim().isNotEmpty ? category.image.trim() : category.image2.trim();
    }
  }
  return '';
}

/// The tile shape of [CollectionViewGrid]. A category grid uses the default wall tile.
const double _collectionTileAspect = 0.6625;

/// The loading placeholder for a cover. Keyed by the cover, so a cover that arrives late starts its own tint.
Widget _coverLoading(String url, {double? aspectRatio}) =>
    _CoverLoading(key: ValueKey<String>(url), url: url, aspectRatio: aspectRatio);

/// How long the blocks take to ease from the neutral into the cover's colour.
const Duration _tintEase = Duration(milliseconds: 200);

/// Cover colours already worked out, so a second visit opens on its tint at once.
final Map<String, Color> _dominantByUrl = <String, Color>{};

/// Crossfades the loading placeholder into the walls, so the page changes in one calm step.
class _Settle extends StatelessWidget {
  const _Settle({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: context.motion(PrismDurations.fast),
      switchInCurve: PrismCurves.enter,
      switchOutCurve: PrismCurves.exitReverse,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: <Widget>[...previous, if (current != null) current]),
      child: child,
    );
  }
}

/// First paint while a collection loads: still blocks in the cover's muted dominant colour, laid out exactly like the
/// loaded grid, so each wall lands on its block. Until that colour is known the blocks are one neutral that eases into
/// the tint. Without a cover it is the plain skeleton, on the same grid.
class _CoverLoading extends StatefulWidget {
  const _CoverLoading({super.key, required this.url, this.aspectRatio});

  final String url;

  /// The loaded grid's tile shape. Null is the default wall tile.
  final double? aspectRatio;

  @override
  State<_CoverLoading> createState() => _CoverLoadingState();
}

class _CoverLoadingState extends State<_CoverLoading> {
  late Color? _dominant = _dominantByUrl[widget.url];

  @override
  void initState() {
    super.initState();
    if (widget.url.isNotEmpty && _dominant == null) unawaited(_resolveDominant());
  }

  Future<void> _resolveDominant() async {
    try {
      final ColorScheme scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(coverImageProvider(widget.url), width: 32),
        brightness: Brightness.dark,
      );
      _dominantByUrl[widget.url] = scheme.primary;
      if (mounted) setState(() => _dominant = scheme.primary);
    } on Object {
      // The blocks stay on the calm neutral.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: PrismSpace.xxs),
        child: LoadingCards(childAspectRatio: widget.aspectRatio),
      );
    }
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color rest = Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.07), scheme.surface);
    // Muted far toward the page, so the blocks read as quiet tile placeholders, not a colour field.
    final Color tint = _dominant == null ? rest : Color.lerp(_dominant, scheme.surface, 0.75)!;
    return Semantics(
      label: context.l10n.coreLoading,
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: tint),
          duration: context.motion(_tintEase),
          curve: PrismCurves.enter,
          builder: (context, color, _) => GridView.builder(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            // The loaded grids' padding, so the walls land on the blocks.
            padding: PrismWallGrid.padding.copyWith(top: PrismSpace.xxs),
            itemCount: 24,
            gridDelegate: PrismWallGrid.delegate(context, aspectRatio: widget.aspectRatio),
            itemBuilder: (context, index) => DecoratedBox(
              decoration: BoxDecoration(color: color, borderRadius: PrismWallGrid.tileRadius),
            ),
          ),
        ),
      ),
    );
  }
}
