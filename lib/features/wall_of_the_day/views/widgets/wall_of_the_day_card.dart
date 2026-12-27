import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/analytics_correlation.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/wallpaper_impression.dart';
import 'package:Prism/core/coins/coins_service.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/router/wallpaper_detail_route.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/wallpaper/wallpaper_display_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/animated/press_scale.dart';
import 'package:Prism/core/widgets/prism/prism_bits.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism_image_tile.dart';
import 'package:Prism/core/widgets/progressive_wallpaper_image.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/category_feed/views/widgets/wallpaper_quick_actions.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_carousel.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_hero_card.dart';
import 'package:Prism/features/wall_of_the_day/biz/bloc/wotd_bloc.j.dart';
import 'package:Prism/features/wall_of_the_day/domain/entities/wall_of_the_day_entity.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

String? _wotdFeaturedDate(DateTime? featuredDayUtc) =>
    featuredDayUtc == null ? null : featuredDayUtc.toUtc().toIso8601String().substring(0, 10);

/// Opens the Wall of the Day and counts it for the daily quest.
void openWallOfTheDay(
  BuildContext context,
  WallOfTheDayEntity entity, {
  required String source,
  String? scopeRequestId,
  String? heroTag,
}) {
  unawaited(
    analytics.track(
      WotdOpenedEvent(
        wallId: entity.wallId,
        source: source,
        featuredDate: _wotdFeaturedDate(entity.featuredDayUtc),
        requestId: scopeRequestId,
      ),
    ),
  );
  CoinsService.instance.reportQuestEvent(QuestEvent.viewWotd);
  final PrismWallpaper? wallpaper = entity.wallpaper;
  final WallpaperSource provider = entity.source == WallpaperSource.unknown ? WallpaperSource.prism : entity.source;
  final String routeRequestId = scopeRequestId ?? AnalyticsCorrelation.newId();
  context.router.push(
    wallpaper != null
        ? WallpaperDetailRoute(
            entity: PrismFeedItem(id: wallpaper.id, wallpaper: wallpaper),
            heroTag: heroTag,
            requestId: routeRequestId,
          )
        : WallpaperDetailRoute(
            wallId: entity.wallId,
            source: provider,
            thumbnailUrl: WallpaperDisplaySource.forWall(
              id: entity.wallId,
              source: provider,
              thumbnail: entity.thumbnailUrl,
              fullUrl: entity.url,
            ).placeholder,
            requestId: routeRequestId,
          ),
  );
}

class WallOfTheDayCard extends StatelessWidget {
  const WallOfTheDayCard({super.key, this.onItemOpened});

  /// Called when the user taps the card to open the Wall of the Day wallpaper.
  final VoidCallback? onItemOpened;

  // The home carousel rebuilds this card on every loop, so count one view per wall per app session.
  static final Set<String> _viewedWallIds = <String>{};

  void _recordViewed(BuildContext context, WallOfTheDayEntity entity) {
    if (!_viewedWallIds.add(entity.wallId)) return;
    unawaited(
      analytics.track(
        WotdViewedEvent(
          wallId: entity.wallId,
          featuredDate: _wotdFeaturedDate(entity.featuredDayUtc),
          requestId: WallpaperImpressionScope.maybeOf(context)?.requestId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WotdBloc, WotdState>(
      builder: (context, state) {
        final entity = state.entity;
        if (entity == null) return const SizedBox.shrink();
        final WallpaperSource source = entity.source == WallpaperSource.unknown ? WallpaperSource.prism : entity.source;
        return WallpaperImpression(
          itemId: entity.wallId,
          provider: source.name,
          surface: AnalyticsSurfaceValue.homeWallpaperGrid,
          source: 'wotd_card',
          index: 0,
          onVisible: () => _recordViewed(context, entity),
          child: _WotdCardContent(entity: entity, onItemOpened: onItemOpened),
        );
      },
    );
  }
}

class _WotdCardContent extends StatelessWidget {
  const _WotdCardContent({required this.entity, this.onItemOpened});

  final WallOfTheDayEntity entity;
  final VoidCallback? onItemOpened;

  FeedItemEntity? get _quickActionItem {
    final PrismWallpaper? wallpaper = entity.wallpaper;
    if (wallpaper != null) return PrismFeedItem(id: wallpaper.id, wallpaper: wallpaper);
    if (entity.url.isEmpty || entity.wallId.isEmpty) return null;
    final WallpaperSource source = entity.source == WallpaperSource.unknown ? WallpaperSource.prism : entity.source;
    final WallpaperCore core = WallpaperCore(
      id: entity.wallId,
      source: source,
      fullUrl: entity.url,
      thumbnailUrl: entity.thumbnailUrl,
      authorName: entity.photographer,
    );
    return switch (source) {
      WallpaperSource.prism => PrismFeedItem(
        id: core.id,
        wallpaper: PrismWallpaper(core: core, firestoreDocumentId: entity.wallDocumentId),
      ),
      WallpaperSource.wallhaven => WallhavenFeedItem(
        id: core.id,
        wallpaper: WallhavenWallpaper(core: core),
      ),
      WallpaperSource.pexels => PexelsFeedItem(
        id: core.id,
        wallpaper: PexelsWallpaper(core: core),
      ),
      _ => null,
    };
  }

  void _openWallpaper(BuildContext context, String? heroTag) {
    onItemOpened?.call();
    openWallOfTheDay(
      context,
      entity,
      source: 'card_tap',
      scopeRequestId: WallpaperImpressionScope.maybeOf(context)?.requestId,
      heroTag: heroTag,
    );
  }

  void _openArchive(BuildContext context) {
    PrismHaptics.tap();
    unawaited(analytics.track(WotdArchiveOpenedEvent(source: 'wotd_card', wallId: entity.wallId)));
    context.router.push(const WotdArchiveRoute());
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String photographer = entity.photographer.trim();
    final PrismWallpaper? wallpaper = entity.wallpaper;
    final String? heroTag = wallpaper == null ? null : prismHeroTag(context, 0, 'wall-of-the-day-${entity.wallId}');
    final FeedItemEntity? item = _quickActionItem;
    final WallpaperDisplaySource display = item == null
        ? WallpaperDisplaySource(thumbnail: entity.thumbnailUrl, full: '')
        : WallpaperDisplaySource.of(item).forBanner();
    final double cardHeight = feedCarouselCardHeight(context);
    final Size? decodeBox = cardHeight > 0 ? Size(cardHeight / 0.6, cardHeight) : null;
    final Widget image = ProgressiveWallpaperImage(
      display: display,
      decodeBox: decodeBox,
      errorBuilder: (context, retry) => _WotdImageError(wallId: entity.wallId, retry: retry),
    );
    final Widget card = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        FeedHeroCard(
          image: heroTag == null || context.reduceMotion
              ? image
              : Hero(tag: heroTag, createRectTween: wallpaperHeroRectTween, child: image),
          semanticLabel: photographer.isEmpty
              ? context.l10n.wallpaperWotdTitle
              : context.l10n.wallpaperWotdByPhotographer(photographer),
          title: photographer.isEmpty ? null : context.l10n.wallpaperWotdByline(photographer),
          textEndInset: _pillEnd + _pillWidth(context) - PrismSpace.md + PrismSpace.sm,
          tag: ClipRRect(
            borderRadius: BorderRadius.circular(PrismRadius.pill),
            child: ColoredBox(
              color: cs.surfaceContainerHigh,
              child: PrismTag(label: context.l10n.wallpaperWotdTitle),
            ),
          ),
          onTap: () {
            PrismHaptics.tap();
            _openWallpaper(context, heroTag);
          },
        ),
        // A sibling of the card, not a child, so the card's own semantics do not swallow it.
        // Bottom right, as on the current app: the target is 16 from the end edge. Its bottom is 26 up, which keeps the
        // centre of the image retry button (24 from the corner) out of reach of the pill.
        PositionedDirectional(
          bottom: _pillBottom,
          end: _pillEnd,
          child: _PastPicksPill(onTap: () => _openArchive(context)),
        ),
      ],
    );
    return item == null ? card : WallpaperQuickActionRegion(item: item, child: card);
  }
}

const double _pillEnd = 16;

class _WotdImageError extends StatefulWidget {
  const _WotdImageError({required this.wallId, required this.retry});

  final String wallId;
  final VoidCallback retry;

  @override
  State<_WotdImageError> createState() => _WotdImageErrorState();
}

class _WotdImageErrorState extends State<_WotdImageError> {
  @override
  void initState() {
    super.initState();
    unawaited(analytics.track(WotdImageFailedEvent(wallId: widget.wallId, retried: false)));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Align(
        alignment: AlignmentDirectional.bottomEnd,
        child: PrismIconButton(
          tooltip: context.l10n.coreRetryImage,
          onPressed: () {
            PrismHaptics.tap();
            unawaited(analytics.track(WotdImageFailedEvent(wallId: widget.wallId, retried: true)));
            widget.retry();
          },
          icon: Icons.refresh_rounded,
        ),
      ),
    );
  }
}

/// The label of the pill. The pill grows with it up to 1.5x text.
TextStyle _pillLabelStyle(BuildContext context) =>
    PrismTextStyles.caption(context).copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: PrismColors.onPrimary);

const int _maxPillWidthCacheEntries = 32;
final Map<(String, TextDirection, double, String?, double?, FontWeight?, double?), double> _pillWidthCache =
    <(String, TextDirection, double, String?, double?, FontWeight?, double?), double>{};

/// The width of the pill: 14 and 8 of padding, a 2 gap, an 18 chevron and the label.
double _pillWidth(BuildContext context) {
  final String text = context.l10n.wallpaperWotdPastPicks;
  final TextDirection direction = Directionality.of(context);
  final TextScaler scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
  final TextStyle style = _pillLabelStyle(context);
  final double scaledFont = scaler.scale(style.fontSize ?? 13);
  final (String, TextDirection, double, String?, double?, FontWeight?, double?) key = (
    text,
    direction,
    scaledFont,
    style.fontFamily,
    style.fontSize,
    style.fontWeight,
    style.letterSpacing,
  );
  final double? cached = _pillWidthCache[key];
  if (cached != null) return cached;
  final TextPainter label = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final double width = 14 + label.width + 2 + 18 + 8;
  label.dispose();
  if (_pillWidthCache.length >= _maxPillWidthCacheEntries) {
    _pillWidthCache.remove(_pillWidthCache.keys.first);
  }
  _pillWidthCache[key] = width;
  return width;
}

const double _pillBottom = 26;

/// Opens the archive of earlier picks. A 36 point translucent tinted pill on the image inside a 48 point tap target.
class _PastPicksPill extends StatelessWidget {
  const _PastPicksPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: context.l10n.wallpaperWotdSeePast,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PressScale(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.scrim.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: cs.onPrimary.withValues(alpha: 0.16)),
                  ),
                  child: SizedBox(
                    key: const ValueKey<String>('wotd-past-picks-pill'),
                    height: 36,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(context.l10n.wallpaperWotdPastPicks, maxLines: 1, style: _pillLabelStyle(context)),
                          const SizedBox(width: 2),
                          const Icon(Icons.chevron_right_rounded, size: 18, color: PrismColors.onPrimary),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
