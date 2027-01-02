import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/coins/economy_config.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/side_safe_column.dart';
import 'package:Prism/core/utils/url_launcher_compat.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/drops/domain/entities/drop_entity.dart';
import 'package:Prism/features/drops/views/widgets/drop_carousel_slide.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_hero_card.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/features/place/views/widgets/place_home_card.dart';
import 'package:Prism/features/session/data/low_data_mode.dart';
import 'package:Prism/features/theme_mode/seasonal_themes.dart';
import 'package:Prism/features/theme_mode/views/theme_mode_bloc_utils.dart';
import 'package:Prism/features/trending/views/widgets/boosted_tag.dart';
import 'package:Prism/features/wall_of_the_day/wall_of_the_day.dart';
import 'package:Prism/features/wrapped/biz/bloc/wrapped_bloc.j.dart';
import 'package:Prism/features/wrapped/domain/wrapped.dart';
import 'package:Prism/features/wrapped/views/widgets/wrapped_home_card.dart';
import 'package:Prism/features/wrapped/wrapped_config.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// How many carousel cards sit side by side for a screen [width]: one on a phone, two on a tablet, so each card stays
/// about 480 wide.
int feedCarouselColumns(double width) => (width / 480).floor().clamp(1, 3);

/// Width the carousel spans: the screen, less the side rail on an iPhone Duo.
double _carouselWidth(BuildContext context) => MediaQuery.sizeOf(context).width - screenSideSafeColumnWidth(context);

/// [feedCarouselColumns] for the carousel in [context]. The unfolded iPhone Duo in landscape is narrower than two
/// 480-wide cards, but shows two, as an iPad in landscape does.
int _carouselColumns(BuildContext context) {
  final int columns = feedCarouselColumns(_carouselWidth(context));
  final bool duoLandscape =
      MediaQuery.orientationOf(context) == Orientation.landscape && screenSideSafeColumnWidth(context) > 0;
  return duoLandscape ? math.max(2, columns) : columns;
}

/// Height over width of a carousel page. Low enough that a phone shows part of the second row of walls.
const double feedCarouselAspect = 0.48;

/// Height of one carousel page: the page is as wide as the carousel divided by its columns, less the
/// [PrismFeedLayout.gridPadding] margin on both sides, and [feedCarouselAspect] times as tall as it is wide. It is 0 while the screen is
/// narrower than the margins, as on the zero-size first frame on Android.
double feedCarouselCardHeight(BuildContext context) => math.max(
  0,
  (_carouselWidth(context) / _carouselColumns(context) - PrismFeedLayout.gridPadding.horizontal) * feedCarouselAspect,
);

/// True when [seasonCards] placed after [otherPages] stay more than [columns] pages from the Wrapped card at
/// [wrappedIndex] in both directions of the loop. A swipe can show partial cards at both viewport edges.
@visibleForTesting
bool seasonCardsClearOfWrapped({
  required int otherPages,
  required int seasonCards,
  required int wrappedIndex,
  required int columns,
}) {
  final int total = otherPages + seasonCards;
  for (int at = otherPages; at < total; at++) {
    if (math.min(at - wrappedIndex, total - at + wrappedIndex) <= columns) return false;
  }
  return true;
}

/// The home carousel: Wall of the Day, the user's Wrapped (in its window), the live Drop, boosted walls, a card for each seasonal theme (in its season,
/// while the theme is off), the promo banner and the first wallpapers as rounded pages, with page dots over the bottom right of the
/// image.
///
/// Auto-advance runs only while the carousel's [TickerMode] is on and its route is current. To pause it, turn
/// [TickerMode] off around it, as the Home screen does while a finger is down and when the tab changes. After any such
/// pause, and when it first shows, it stays still for one more second, then waits a full interval before it turns a
/// page.
class FeedCarousel extends StatefulWidget {
  const FeedCarousel({
    super.key,
    required this.previewWalls,
    this.boostedWalls = const <PrismWallpaper>[],
    this.liveDrop,
    this.onWallShown,
    this.onItemOpened,
  });

  final List<PrismFeedItem> previewWalls;

  /// Walls with a live boost. They follow the Wall of the Day, so a boost buys one of the first views of the home.
  final List<PrismWallpaper> boostedWalls;

  /// The live Drop. It gets a page right after the Wall of the Day while the Drops flag is on.
  final DropEntity? liveDrop;

  /// Called after a preview wallpaper meets the visibility and dwell threshold.
  final ValueChanged<PrismFeedItem>? onWallShown;

  /// Called when a user opens an item from the carousel (used to track time-to-first-open).
  final VoidCallback? onItemOpened;

  @override
  State<FeedCarousel> createState() => _FeedCarouselState();
}

class _FeedCarouselState extends State<FeedCarousel> with WidgetsBindingObserver {
  final _CarouselPageNotifier _currentPage = _CarouselPageNotifier();
  List<String> _pageIds = const <String>[];
  final CarouselSliderController _controller = CarouselSliderController();

  bool _showsDrop(DropEntity? drop) =>
      drop != null && EconomyConfig.notifier.value.flags.dropsEnabled && drop.isLiveAt(DateTime.now());

  Timer? _dropEndTimer;
  Timer? _seasonEndTimer;

  /// Whether the carousel can be seen: its tickers run and its route is on top. False until the first build, so a
  /// carousel that mounts visible (as For you does when its tab comes back) settles before it turns a page.
  bool _visible = false;

  /// True for [_settleAfterPause] after the carousel becomes visible again, so a touch or a tab change is never
  /// followed at once by an unrelated page turn.
  bool _settling = false;
  Timer? _settleTimer;
  static const Duration _settleAfterPause = Duration(seconds: 1);

  /// Looked up only once the Wrapped window opens, so Home never touches Wrapped outside it.
  WrappedBloc? _wrapped;
  StreamSubscription<WrappedState>? _wrappedChanges;
  StreamSubscription<String>? _wrappedUserChanges;
  Timer? _wrappedWindowTimer;
  String _wrappedUid = '';

  /// The open Prism Place canvas for the Home card. Null while the flag is off or no canvas is open.
  PlaceCanvas? _placeCanvas;
  Timer? _placeRetry;
  Timer? _placeEndTimer;

  /// Bumped by every Place read. A read that finishes after a newer one started is dropped.
  int _placeLoadGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    LowDataMode.enabled.addListener(_onLowDataModeChanged);
    _scheduleDropEnd();
    _scheduleSeasonEnd();
    _wrappedUid = _currentWrappedUid;
    _refreshWrapped();
    if (PlaceConfig.enabled) unawaited(_loadPlace(retry: true));
  }

  /// Reads the newest canvas. An empty or failed first read tries once more after a short wait. Later reads (app
  /// resume) replace the card, or drop it when no canvas is open any more.
  Future<void> _loadPlace({bool retry = false}) async {
    if (!PlaceConfig.enabled) return;
    final int generation = ++_placeLoadGeneration;
    PlaceCanvas? open;
    bool failed = false;
    try {
      final PlaceCanvas? canvas = await getIt<PlaceRepository>().latest();
      if (canvas != null && canvas.isOpenAt(DateTime.now())) open = canvas;
    } catch (_) {
      // Home works without the Place card.
      failed = true;
    }
    if (!mounted || generation != _placeLoadGeneration) return;
    if (open == null && retry) {
      _placeRetry?.cancel();
      _placeRetry = Timer(const Duration(seconds: 20), () => unawaited(_loadPlace()));
    }
    if (failed && _placeCanvas != null) return;
    if (_placeCanvas?.weekKey != open?.weekKey || (_placeCanvas == null) != (open == null)) {
      setState(() => _placeCanvas = open);
    } else if (open != null) {
      _placeCanvas = open;
    }
    _schedulePlaceEnd(open);
  }

  /// The card is only built while the canvas is open, so rebuild just after the canvas ends.
  void _schedulePlaceEnd(PlaceCanvas? canvas) {
    _placeEndTimer?.cancel();
    _placeEndTimer = null;
    if (canvas == null) return;
    final Duration left = canvas.endsAt.difference(DateTime.now());
    if (left <= Duration.zero) return;
    _placeEndTimer = Timer(left + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  void _onLowDataModeChanged() {
    if (mounted) setState(() {});
  }

  String get _currentWrappedUid => app_state.prismUser.loggedIn ? app_state.prismUser.id.trim() : '';

  WrappedBloc _watchWrapped() {
    final WrappedBloc bloc = _wrapped ??= getIt<WrappedBloc>();
    _wrappedChanges ??= bloc.stream.listen((_) {
      if (mounted) setState(() {});
    });
    _wrappedUserChanges ??= bloc.userChanges.listen((uid) {
      if (uid == _wrappedUid) return;
      _wrappedUid = uid;
      _refreshWrapped();
    });
    return bloc;
  }

  void _refreshWrapped() {
    if (WrappedConfig.isOpen(DateTime.now())) {
      // Nothing tracks sign-ins before the bloc is watched, so read the account when the window opens.
      if (_wrapped == null) _wrappedUid = _currentWrappedUid;
      // Watch even for a guest, so a sign-in inside the window loads the new account's Wrapped.
      final WrappedBloc bloc = _watchWrapped();
      if (_wrappedUid.isNotEmpty) bloc.add(WrappedEvent.load(_wrappedUid));
    }
    if (mounted) setState(() {});
    _scheduleWrappedWindowCheck();
  }

  void _scheduleWrappedWindowCheck() {
    _wrappedWindowTimer?.cancel();
    final DateTime now = DateTime.now();
    final DateTime nextDay = DateTime(now.year, now.month, now.day + 1);
    _wrappedWindowTimer = Timer(nextDay.difference(now), _refreshWrapped);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool visible = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (visible == _visible) return;
    _visible = visible;
    _settleTimer?.cancel();
    _settling = true;
    if (!visible) return;
    _settleTimer = Timer(_settleAfterPause, () {
      if (mounted) setState(() => _settling = false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleSeasonEnd();
      _refreshWrapped();
      if (PlaceConfig.enabled) unawaited(_loadPlace());
    }
  }

  @override
  void didUpdateWidget(FeedCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.liveDrop?.endsAt != oldWidget.liveDrop?.endsAt) _scheduleDropEnd();
    _scheduleSeasonEnd();
  }

  @override
  void dispose() {
    LowDataMode.enabled.removeListener(_onLowDataModeChanged);
    _placeRetry?.cancel();
    _placeEndTimer?.cancel();
    _dropEndTimer?.cancel();
    _seasonEndTimer?.cancel();
    _settleTimer?.cancel();
    _wrappedWindowTimer?.cancel();
    _currentPage.dispose();
    unawaited(_wrappedChanges?.cancel());
    unawaited(_wrappedUserChanges?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _scheduleDropEnd() {
    _dropEndTimer?.cancel();
    final DropEntity? drop = widget.liveDrop;
    if (drop == null) return;
    final Duration left = drop.endsAt.difference(DateTime.now());
    if (left <= Duration.zero) return;
    _dropEndTimer = Timer(left, () {
      if (!mounted) return;
      setState(() {});
    });
  }

  /// Rebuilds when the next season card starts or ends.
  void _scheduleSeasonEnd() {
    _seasonEndTimer?.cancel();
    final DateTime now = seasonNow();
    final Duration? left = seasonalThemes
        .expand((season) => <DateTime>[season.promo.start, season.promo.end])
        .map((boundary) => boundary.difference(now))
        .where((left) => left > Duration.zero)
        .fold<Duration?>(null, (soonest, left) => soonest == null || left < soonest ? left : soonest);
    if (left == null) return;
    _seasonEndTimer = Timer(left, () {
      if (!mounted) return;
      setState(() {});
      _scheduleSeasonEnd();
    });
  }

  void _openDrop() {
    PrismHaptics.tap();
    widget.onItemOpened?.call();
    final int dropIdx = _pageIds.indexOf('drop');
    unawaited(
      analytics.track(
        FeedDropSlideTappedEvent(dropId: widget.liveDrop?.weekKey ?? '', index: dropIdx >= 0 ? dropIdx : null),
      ),
    );
    unawaited(context.router.push(const DropsRoute()));
  }

  void _openBanner() {
    PrismHaptics.tap();
    unawaited(
      analytics.track(
        const SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          action: AnalyticsActionValue.bannerTapped,
          sourceContext: 'personalized_feed_carousel_banner',
        ),
      ),
    );
    openPrismLink(context, app_state.bannerURL);
  }

  void _trySeasonalTheme(SeasonalTheme season) {
    PrismHaptics.tap();
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          action: AnalyticsActionValue.bannerTapped,
          sourceContext: '${season.name}_theme_banner',
        ),
      ),
    );
    unawaited(
      analytics.track(
        SeasonalAnnouncementOpenedEvent(season: season.name, surface: SeasonalAnnouncementSurfaceValue.homeCard),
      ),
    );
    unawaited(
      analytics.track(SeasonalThemeAppliedEvent(season: season.name, source: SeasonalThemeSourceValue.homeCard)),
    );
    final bool light = Theme.of(context).brightness == Brightness.light;
    final String? lightThemeId = season.lightThemeId;
    if (light && lightThemeId != null) {
      context.setPrismLightTheme(lightThemeId);
    } else {
      context.setPrismDarkTheme(season.themeId, mode: light ? ThemeMode.dark : null);
    }
    unawaited(context.router.push(const ThemeViewRoute()));
  }

  void _openWall(PrismFeedItem wall, int feedIndex, String sourceContext, String heroTag) {
    PrismHaptics.tap();
    widget.onItemOpened?.call();
    unawaited(
      analytics.track(
        SurfaceActionTappedEvent(
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          action: AnalyticsActionValue.carouselItemOpened,
          sourceContext: sourceContext,
          itemType: ItemTypeValue.wallpaper,
          itemId: wall.id,
          index: feedIndex,
          requestId: WallpaperImpressionScope.maybeOf(context)?.requestId,
          provider: wall.source.name,
          isBoosted: sourceContext == 'personalized_feed_carousel_boosted' ? true : null,
        ),
      ),
    );
    context.router.push(
      WallpaperDetailRoute(
        entity: wall,
        heroTag: heroTag,
        requestId: WallpaperImpressionScope.maybeOf(context)?.requestId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasWotd = context.select((WotdBloc bloc) => bloc.state.entity != null);
    final String bannerImage = app_state.topImageLink;
    final String remoteBannerTitle = app_state.bannerText;
    final String bannerTitle = app_state.bannerTextOn
        ? (remoteBannerTitle.trim().isEmpty ? context.l10n.coreDefaultBanner : remoteBannerTitle)
        : '';
    final double height = feedCarouselCardHeight(context);
    final double width = _carouselWidth(context);
    final int columns = _carouselColumns(context);
    final int memCacheHeight = (height * MediaQuery.devicePixelRatioOf(context)).round();
    final WrappedBloc? wrappedBloc = _wrapped;
    final WrappedYear? wrapped = wrappedBloc == null
        ? null
        : wrappedForHome(wrappedBloc.state, _currentWrappedUid, DateTime.now());
    List<SeasonalTheme> seasons = seasonalThemes
        .where((season) => season.inSeason() && !season.isActive(context))
        .toList();
    final bool showsDrop = _showsDrop(widget.liveDrop);
    final PlaceCanvas? canvas = _placeCanvas;
    final PlaceCanvas? place = PlaceConfig.enabled && canvas != null && canvas.isOpenAt(DateTime.now()) ? canvas : null;
    // Place seasons last on multi-column layouts, and omit them if the loop still brings them alongside Wrapped.
    final bool seasonsLast = wrapped != null && columns > 1;
    if (seasonsLast &&
        !seasonCardsClearOfWrapped(
          otherPages:
              (hasWotd ? 2 : 1) +
              (place != null ? 1 : 0) +
              (showsDrop ? 1 : 0) +
              widget.boostedWalls.length +
              (bannerImage.trim().isNotEmpty ? 1 : 0) +
              widget.previewWalls.length,
          seasonCards: seasons.length,
          wrappedIndex: hasWotd ? 1 : 0,
          columns: columns,
        )) {
      seasons = const <SeasonalTheme>[];
    }
    final List<String> pageIds = <String>[
      if (hasWotd) 'wotd',
      if (wrapped != null) 'wrapped',
      if (place != null) 'place',
      if (showsDrop) 'drop',
      for (final PrismWallpaper wall in widget.boostedWalls) 'boosted:${wall.core.id}',
      if (!seasonsLast)
        for (final SeasonalTheme season in seasons) season.name,
      if (bannerImage.trim().isNotEmpty) 'banner',
      for (final PrismFeedItem wall in widget.previewWalls) 'preview:${wall.id}',
      if (seasonsLast)
        for (final SeasonalTheme season in seasons) season.name,
    ];
    final int currentIndex = _currentPage.value;
    if (_pageIds.isNotEmpty && currentIndex < _pageIds.length) {
      final int preservedPage = pageIds.indexOf(_pageIds[currentIndex]);
      if (preservedPage >= 0 && (preservedPage != currentIndex || pageIds.length != _pageIds.length)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _controller.jumpToPage(preservedPage);
        });
      }
    }
    _pageIds = pageIds;
    final List<Widget Function(int realIndex)> pages = <Widget Function(int)>[
      if (hasWotd) (_) => WallOfTheDayCard(onItemOpened: widget.onItemOpened),
      if (wrapped != null) (_) => WrappedHomeCard(year: wrapped, memCacheHeight: memCacheHeight),
      if (place != null) (_) => PlaceHomeCard(canvas: place, memCacheHeight: memCacheHeight),
      if (showsDrop)
        (_) => DropCarouselSlide(
          drop: widget.liveDrop!,
          now: DateTime.now(),
          memCacheHeight: memCacheHeight,
          onTap: _openDrop,
        ),
      for (int i = 0; i < widget.boostedWalls.length; i++)
        (int realIndex) => _boostedCard(widget.boostedWalls[i], i, realIndex),
      if (!seasonsLast)
        for (final SeasonalTheme season in seasons) (_) => _seasonCard(season),
      if (bannerImage.trim().isNotEmpty)
        (_) => FeedHeroCard(
          image: PrismImageTile(url: pexelsBannerUrl(bannerImage), memCacheHeight: memCacheHeight),
          semanticLabel: bannerTitle.isEmpty ? context.l10n.wallpaperFeedAnnouncement : bannerTitle,
          title: bannerTitle,
          onTap: _openBanner,
        ),
      for (int i = 0; i < widget.previewWalls.length; i++)
        (int realIndex) => _previewCard(widget.previewWalls[i], i, realIndex),
      if (seasonsLast)
        for (final SeasonalTheme season in seasons) (_) => _seasonCard(season),
    ];
    if (pages.isEmpty) {
      _currentPage.resetSilently();
      return const SizedBox.shrink();
    }
    final bool moving = pages.length > 1;
    return Stack(
      children: <Widget>[
        CarouselSlider.builder(
          carouselController: _controller,
          itemCount: pages.length,
          options: CarouselOptions(
            height: height,
            viewportFraction: 1 / columns,
            padEnds: columns == 1,
            // The Home tab stays built under other tabs and pushed routes. Only turn pages that someone can see, and
            // not while they settle after a touch or a tab change, or in Data saver mode.
            autoPlay: moving && !context.reduceMotion && !LowDataMode.enabled.value && _visible && !_settling,
            autoPlayInterval: const Duration(seconds: 5),
            autoPlayCurve: PrismCurves.move,
            autoPlayAnimationDuration: PrismDurations.base,
            enableInfiniteScroll: moving,
            onPageChanged: (int index, CarouselPageChangedReason reason) {
              if (!mounted) return;
              final int previous = _currentPage.value;
              _currentPage.value = index;
              if (reason == CarouselPageChangedReason.manual && previous != index) {
                unawaited(
                  analytics.track(
                    FeedCarouselSwipedEvent(
                      fromIndex: previous,
                      toIndex: index,
                      fromCard: _carouselCardKind(previous),
                      toCard: _carouselCardKind(index),
                    ),
                  ),
                );
              }
            },
          ),
          itemBuilder: (BuildContext context, int i, int realIndex) =>
              Padding(padding: PrismFeedLayout.gridPadding, child: pages[i](realIndex)),
        ),
        if (moving)
          Positioned(
            right: width - width / columns + PrismFeedLayout.gridPadding.right + PrismSpace.sm,
            bottom: PrismSpace.sm,
            child: ValueListenableBuilder<int>(
              valueListenable: _currentPage,
              builder: (context, current, _) =>
                  FeedCarouselDots(current: current.clamp(0, pages.length - 1), count: pages.length),
            ),
          ),
      ],
    );
  }

  String? _carouselCardKind(int index) {
    if (index < 0 || index >= _pageIds.length) return null;
    final String raw = _pageIds[index];
    final int colon = raw.indexOf(':');
    return colon > 0 ? raw.substring(0, colon) : raw;
  }

  Widget _seasonCard(SeasonalTheme season) => FeedHeroCard(
    image: season.bannerArt,
    semanticLabel: season.bannerTitle(context.l10n),
    title: season.bannerTitle(context.l10n),
    subtitle: season.bannerSubtitle(context.l10n),
    onTap: () => _trySeasonalTheme(season),
  );

  Widget _boostedCard(PrismWallpaper wall, int index, int realIndex) => _wallCard(
    PrismFeedItem(id: wall.id, wallpaper: wall),
    index,
    realIndex: realIndex,
    source: 'personalized_feed_carousel_boosted',
    tag: const BoostedTag(),
  );

  Widget _previewCard(PrismFeedItem wall, int feedIndex, int realIndex) => _wallCard(
    wall,
    feedIndex,
    realIndex: realIndex,
    source: 'personalized_feed_carousel',
    onVisible: () => widget.onWallShown?.call(wall),
  );

  Widget _wallCard(
    PrismFeedItem wall,
    int index, {
    required String source,
    required int realIndex,
    Widget? tag,
    VoidCallback? onVisible,
  }) {
    final String heroTag = prismHeroTag(this, realIndex, '$source-${wall.id}');
    // The card is about 1100 px wide on a phone: the thumbnail is too small, so it shows first and the display
    // picture fades in over it. The decode box is the card, fixed, so a Hero flight does not decode again.
    final Size decodeBox = Size(
      math.max(0, _carouselWidth(context) / _carouselColumns(context) - PrismFeedLayout.gridPadding.horizontal),
      feedCarouselCardHeight(context),
    );
    final Widget image = ProgressiveWallpaperImage(
      display: WallpaperDisplaySource.of(wall).forBanner(),
      decodeBox: decodeBox,
    );
    return WallpaperImpression(
      itemId: wall.id,
      provider: wall.source.name,
      surface: AnalyticsSurfaceValue.homeWallpaperGrid,
      source: source,
      index: index,
      onVisible: onVisible,
      child: WallpaperQuickActionRegion(
        item: wall,
        child: FeedHeroCard(
          image: context.reduceMotion
              ? image
              : Hero(tag: heroTag, createRectTween: wallpaperHeroRectTween, child: image),
          semanticLabel: wall.semanticLabel(context.l10n),
          tag: tag,
          badge: isPremiumFeedItem(wall) ? const PremiumStarBadge() : null,
          onTap: () => _openWall(wall, index, source, heroTag),
        ),
      ),
    );
  }
}

/// Tracks the active carousel page without triggering full [FeedCarousel] rebuilds on page turns.
class _CarouselPageNotifier extends ChangeNotifier implements ValueListenable<int> {
  int _value = 0;

  @override
  int get value => _value;

  set value(int next) {
    if (_value == next) return;
    _value = next;
    notifyListeners();
  }

  /// Resets to 0 during build when the carousel empties and unmounts its dots listener.
  void resetSilently() {
    _value = 0;
  }
}

/// The page dots, drawn in white with a soft shadow so they read over any image. They never take a touch, so swipes
/// and taps reach the page under them.
class FeedCarouselDots extends StatelessWidget {
  const FeedCarouselDots({required this.current, required this.count});

  final int current;
  final int count;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < count; i++)
              AnimatedContainer(
                duration: context.motion(PrismDurations.fast),
                curve: PrismCurves.enter,
                width: current == i ? 16 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(PrismRadius.pill),
                  color: Colors.white.withValues(alpha: current == i ? 1 : 0.5),
                  boxShadow: <BoxShadow>[
                    BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 4, offset: const Offset(0, 1)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
