import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/premium_wall_utils.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/ai_content_filter.dart';
import 'package:Prism/core/wallpaper/wallpaper_core.dart';
import 'package:Prism/core/widgets/depth_tag.dart';
import 'package:Prism/core/widgets/home/wallpapers/see_more_button.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/spatial_tag.dart';
import 'package:Prism/features/favourite_walls/biz/bloc/favourite_walls_bloc.j.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/navigation/views/widgets/upload_bottom_panel.dart';
import 'package:Prism/features/public_profile/biz/bloc/public_profile_bloc.j.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_wall_entity.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The wallpapers of a profile, as a sliver: empty and error states, then the shared grid with a See more cell.
/// [ownProfile] changes the empty state into an invitation to upload. It also keeps the user's own walls visible when
/// AI walls are hidden.
class UserProfileGrid extends StatefulWidget {
  const UserProfileGrid({super.key, this.ownProfile = false});

  final bool ownProfile;

  @override
  State<UserProfileGrid> createState() => _UserProfileGridState();
}

class _UserProfileGridState extends State<UserProfileGrid> {
  static const int _maxEmptyPages = 5;

  int _emptyPagesLoaded = 0;
  bool _emptyPageLoadScheduled = false;
  String? _lastProfileId;

  int? _visibleWallCountAtSeeMore;
  int _seeMorePages = 0;
  String? _seeMoreProfileId;

  bool get ownProfile => widget.ownProfile;

  /// A page that hides every wall asks for the next one, up to [_maxEmptyPages] times.
  void _loadMoreWhileEmpty(PublicProfileBloc bloc, SettingsLocalDataSource settings, String profileId) {
    if (_emptyPageLoadScheduled) return;
    _emptyPageLoadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _emptyPageLoadScheduled = false;
      final PublicProfileState current = bloc.state;
      if (!mounted ||
          bloc.isClosed ||
          ownProfile ||
          AiContentFilter.showsAi(settings) ||
          current.profileId != profileId ||
          current.status != LoadStatus.success ||
          current.isFetchingMoreWalls ||
          !current.hasMoreWalls ||
          _emptyPagesLoaded >= _maxEmptyPages) {
        return;
      }
      _emptyPagesLoaded += 1;
      bloc.add(const PublicProfileEvent.fetchMoreWallsRequested());
    });
  }

  void _seeMore(PublicProfileBloc bloc, int visible, bool hideAi) {
    if (!ownProfile && hideAi) {
      _visibleWallCountAtSeeMore = visible;
      _seeMorePages = 1;
      _seeMoreProfileId = bloc.state.profileId;
    } else {
      _clearSeeMore();
    }
    bloc.add(const PublicProfileEvent.fetchMoreWallsRequested());
  }

  void _continueSeeMore(PublicProfileBloc bloc, PublicProfileState state, bool hideAi) {
    final int? from = _visibleWallCountAtSeeMore;
    if (from == null) return;
    if (ownProfile ||
        !hideAi ||
        state.profileId != _seeMoreProfileId ||
        state.status != LoadStatus.success ||
        !state.hasMoreWalls) {
      _clearSeeMore();
      return;
    }
    final List<PublicProfileWallEntity> visibleWalls = state.walls
        .where((wall) => !wall.isAiGenerated)
        .toList(growable: false);
    if (visibleWalls.length > from || _seeMorePages >= _maxEmptyPages) {
      _clearSeeMore();
      return;
    }
    _seeMorePages += 1;
    bloc.add(const PublicProfileEvent.fetchMoreWallsRequested());
  }

  void _clearSeeMore() {
    _visibleWallCountAtSeeMore = null;
    _seeMorePages = 0;
    _seeMoreProfileId = null;
  }

  @override
  Widget build(BuildContext context) {
    final PublicProfileBloc bloc = context.read<PublicProfileBloc>();
    return ValueListenableBuilder<int>(
      valueListenable: personalizedFeedSettingsRevision,
      builder: (context, _, _) => _buildGrid(context, bloc),
    );
  }

  Widget _buildGrid(BuildContext context, PublicProfileBloc bloc) {
    final SettingsLocalDataSource settings = getIt<SettingsLocalDataSource>();
    final bool hideAi = !ownProfile && !AiContentFilter.showsAi(settings);
    return BlocConsumer<PublicProfileBloc, PublicProfileState>(
      buildWhen: (previous, current) =>
          previous.profileId != current.profileId ||
          previous.status != current.status ||
          previous.walls != current.walls ||
          previous.hasMoreWalls != current.hasMoreWalls ||
          previous.isFetchingMoreWalls != current.isFetchingMoreWalls,
      listenWhen: (previous, current) {
        return current.status == LoadStatus.loading ||
            (_visibleWallCountAtSeeMore != null &&
                ((previous.isFetchingMoreWalls && !current.isFetchingMoreWalls) ||
                    current.profileId != _seeMoreProfileId ||
                    (current.status != LoadStatus.success && !current.isFetchingMoreWalls)));
      },
      listener: (context, state) {
        if (state.status == LoadStatus.loading) {
          _emptyPagesLoaded = 0;
          _clearSeeMore();
          return;
        }
        if (_visibleWallCountAtSeeMore == null) return;
        if (state.profileId != _seeMoreProfileId ||
            (state.status == LoadStatus.failure && !state.isFetchingMoreWalls)) {
          _clearSeeMore();
          return;
        }
        _continueSeeMore(bloc, state, !ownProfile && !AiContentFilter.showsAi(settings));
      },
      builder: (context, state) {
        if (_lastProfileId != state.profileId) {
          _lastProfileId = state.profileId;
          _emptyPagesLoaded = 0;
          _clearSeeMore();
          _emptyPageLoadScheduled = false;
        }
        if (state.status == LoadStatus.initial || (state.status == LoadStatus.loading && state.walls.isEmpty)) {
          return const SliverToBoxAdapter(child: LoadingCards());
        }
        final List<PublicProfileWallEntity> walls = hideAi
            ? state.walls.where((wall) => !wall.isAiGenerated).toList(growable: false)
            : state.walls;
        final bool failed = state.status == LoadStatus.failure;
        final Widget retryState = GlintState(
          kind: GlintStateKind.error,
          title: context.l10n.accountCouldNotLoadWallpapers,
          body: context.l10n.accountConnectionTryAgain,
          actionLabel: context.l10n.accountTryAgain,
          onAction: () => bloc.add(const PublicProfileEvent.refreshRequested()),
          // The profile header above owns the screen's primary action (Follow, or Complete profile).
          actionVariant: PrismButtonVariant.tonal,
        );
        if (walls.isNotEmpty || !hideAi) _emptyPagesLoaded = 0;
        final bool morePagesToTry = hideAi && state.hasMoreWalls && !failed && _emptyPagesLoaded < _maxEmptyPages;
        if (walls.isEmpty && hideAi && state.isFetchingMoreWalls) {
          return const SliverToBoxAdapter(child: LoadingCards());
        }
        if (walls.isEmpty && morePagesToTry) {
          if (!state.isFetchingMoreWalls && state.status != LoadStatus.loading) {
            _loadMoreWhileEmpty(bloc, settings, state.profileId);
          }
          return const SliverToBoxAdapter(child: LoadingCards());
        }
        if (walls.isEmpty && hideAi && !failed && state.walls.isNotEmpty) {
          if (state.hasMoreWalls) {
            return SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: PrismSpace.xxl),
                child: PrismInlineState(
                  icon: Icons.auto_awesome_rounded,
                  title: context.l10n.accountNoWallpapersYet,
                  actionLabel: context.l10n.wallpaperTryAgain,
                  onAction: () => bloc.add(const PublicProfileEvent.fetchMoreWallsRequested()),
                ),
              ),
            );
          }
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: PrismSpace.xxl),
              child: PrismInlineState(
                icon: Icons.auto_awesome_rounded,
                title: context.l10n.feedNoHumanWalls,
                actionLabel: context.l10n.feedShowAiWalls,
                onAction: () async {
                  await setShowAiWallpapers(settings, true);
                  if (mounted && !bloc.isClosed) bloc.add(const PublicProfileEvent.refreshRequested());
                },
              ),
            ),
          );
        }
        if (walls.isEmpty && ownProfile && !failed) {
          return _OwnEmptyGallery(key: ValueKey<String>(app_state.prismUser.id), userId: app_state.prismUser.id);
        }
        if (walls.isEmpty) {
          return SliverToBoxAdapter(
            child: Padding(
              // A small top gap: the empty gallery follows the header and cards closely, content first.
              padding: const EdgeInsets.only(top: PrismSpace.md, bottom: PrismSpace.xxl),
              child: failed
                  ? retryState
                  : GlintState(
                      kind: GlintStateKind.empty,
                      title: context.l10n.accountNoWallpapersYet,
                      actionVariant: PrismButtonVariant.tonal,
                    ),
            ),
          );
        }
        final bool viewerPremium = app_state.prismUser.premium;
        final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: PrismWallGrid.columns(context));
        return SliverMainAxisGroup(
          slivers: <Widget>[
            if (failed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: PrismSpace.md),
                  child: retryState,
                ),
              ),
            SliverPadding(
              padding: PrismWallGrid.padding,
              sliver: SliverGrid.builder(
                gridDelegate: PrismWallGrid.delegate(context, footerHeight: favouriteFooterHeight),
                itemCount: walls.length + (state.hasMoreWalls ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == walls.length) {
                    return SeeMoreButton(
                      seeMoreLoader: state.isFetchingMoreWalls,
                      func: () => _seeMore(bloc, walls.length, hideAi),
                    );
                  }
                  final PublicProfileWallEntity wall = walls[index];
                  final String heroTag = prismHeroTag(bloc, index, wall.id);
                  final String thumb = normalizeWallpaperThumbnailUrl(wall.wallpaperThumb?.trim() ?? '');
                  final bool premiumWall = isPremiumWall(
                    app_state.premiumCollections,
                    wall.collections ?? const <String>[],
                  );
                  final Widget? depthTag = stackTags(<Widget?>[
                    depthTagFor(wall.depthTier),
                    spatialTagFor(wall.spatial?.tier),
                  ]);
                  return FavouriteWallpaperCard(
                    item: wall.toFeedItem(),
                    child: PrismWallTile(
                      key: ValueKey<String>(wall.id),
                      memCacheHeight: decodeHeight,
                      url: thumb.startsWith('http://') || thumb.startsWith('https://') ? thumb : '',
                      heroTag: heroTag,
                      semanticLabel: wallpaperSemanticLabel(wall.by, context.l10n),
                      overlay: !viewerPremium && premiumWall
                          ? Stack(fit: StackFit.expand, children: <Widget>[const _PremiumMark(), ?depthTag])
                          : depthTag,
                      onTap: () {
                        PrismHaptics.tap();
                        context.router.push(
                          WallpaperDetailRoute(
                            entity: wall.toFeedItem(),
                            analyticsSurface: AnalyticsSurfaceValue.profileWallpaperView,
                            heroTag: heroTag,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The owner's empty gallery: one line with an Upload button, then the owner's favourites, so the profile shows
/// wallpapers before any upload exists.
class _OwnEmptyGallery extends StatefulWidget {
  const _OwnEmptyGallery({super.key, required this.userId});

  final String userId;

  // ponytail: a fixed preview; See all opens Favourites for the rest.
  static const int _maxFavourites = 12;

  @override
  State<_OwnEmptyGallery> createState() => _OwnEmptyGalleryState();
}

class _OwnEmptyGalleryState extends State<_OwnEmptyGallery> {
  @override
  void initState() {
    super.initState();
    // The same cached load the Favourites tab and the wallpaper screen start. Nothing happens when it ran already.
    final FavouriteWallsBloc favourites = context.read<FavouriteWallsBloc>();
    final String userId = widget.userId;
    if (favourites.state.status == LoadStatus.initial || favourites.state.userId != userId) {
      favourites.add(FavouriteWallsEvent.started(userId: userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FavouriteWallsBloc, FavouriteWallsState>(
      builder: (context, state) {
        final bool matchesAccount = state.userId == widget.userId;
        final List<FavouriteWallEntity> walls = applyFavouritesView(
          matchesAccount ? state.items : const <FavouriteWallEntity>[],
          sort: state.sort,
        ).where((wall) => wall is! LegacyFavouriteWall).toList(growable: false);
        final int columns = PrismWallGrid.columns(context);
        int shown = walls.length.clamp(0, _OwnEmptyGallery._maxFavourites);
        if (shown > columns) shown -= shown % columns;
        final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: columns);
        return SliverMainAxisGroup(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.sm, PrismSpace.page, PrismSpace.sm),
                // One line on a phone; with large text the button wraps below instead of overflowing.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: PrismSpace.sm,
                  runSpacing: PrismSpace.xs,
                  children: <Widget>[
                    Text(context.l10n.accountNoWallpapersYet, style: PrismTextStyles.body(context)),
                    PrismButton(
                      label: context.l10n.wallpaperUploadTitle,
                      variant: PrismButtonVariant.tonal,
                      size: PrismButtonSize.compact,
                      onPressed: () => showPrismSheet<void>(context, builder: (_) => const UploadBottomPanel()),
                    ),
                  ],
                ),
              ),
            ),
            if (!matchesAccount || (state.status == LoadStatus.loading && shown == 0))
              const SliverToBoxAdapter(child: LoadingCards())
            else if (state.status == LoadStatus.failure)
              SliverToBoxAdapter(
                child: PrismInlineState(
                  icon: Icons.cloud_off_rounded,
                  title: context.l10n.accountCouldNotLoadWallpapers,
                  actionLabel: context.l10n.accountTryAgain,
                  onAction: () =>
                      context.read<FavouriteWallsBloc>().add(FavouriteWallsEvent.started(userId: widget.userId)),
                ),
              ),
            if (shown > 0) ...<Widget>[
              SliverPadding(
                padding: PrismWallGrid.padding,
                sliver: SliverToBoxAdapter(
                  child: PrismSectionHeader(
                    title: context.l10n.wallpaperFavouritesTitle,
                    actionLabel: walls.length > shown ? context.l10n.economySeeAll : null,
                    onAction: walls.length > shown ? () => context.router.push(const FavouriteWallpaperRoute()) : null,
                    padding: const EdgeInsets.only(top: PrismSpace.md, bottom: PrismSpace.sm),
                  ),
                ),
              ),
              SliverPadding(
                padding: PrismWallGrid.padding,
                sliver: SliverGrid.builder(
                  gridDelegate: PrismWallGrid.delegate(context),
                  itemCount: shown,
                  itemBuilder: (context, index) {
                    final FavouriteWallEntity wall = walls[index];
                    final String heroTag = prismHeroTag(this, index, '${wall.source.name}:${wall.id}');
                    return PrismWallTile(
                      key: ValueKey<String>('${wall.source.name}:${wall.id}'),
                      memCacheHeight: decodeHeight,
                      url: wall.thumbnailUrl,
                      fallbackUrl: wall.fullUrl,
                      heroTag: heroTag,
                      semanticLabel: wallpaperSemanticLabel(wall.authorName, context.l10n),
                      onTap: () {
                        PrismHaptics.tap();
                        context.router.push(
                          WallpaperDetailRoute(
                            entity: wall.toFeedItem(),
                            analyticsSurface: AnalyticsSurfaceValue.favouriteWallpaperView,
                            heroTag: heroTag,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A small star on a scrim, top end of a tile, for wallpapers that need Pro.
class _PremiumMark extends StatelessWidget {
  const _PremiumMark();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(PrismSpace.xs),
        child: DecoratedBox(
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.38), shape: BoxShape.circle),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(
              Icons.star_rounded,
              size: 16,
              color: Colors.white,
              semanticLabel: context.l10n.accountProWallpaperSemantics,
            ),
          ),
        ),
      ),
    );
  }
}
