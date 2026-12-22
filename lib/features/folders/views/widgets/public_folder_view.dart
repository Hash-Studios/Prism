import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/auth/user_model.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/wallpaper/wallpaper_variants.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/category_feed/domain/entities/feed_item_entity.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/widgets/favourite_wallpaper_card.dart';
import 'package:Prism/features/folders/biz/public_folder_cubit.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_save_run.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/views/folder_share.dart';
import 'package:Prism/features/folders/views/widgets/folder_save_views.dart';
import 'package:Prism/features/folders/views/widgets/folder_sections_view.dart';
import 'package:Prism/features/moods/views/widgets/wall_ids_grid.dart';
import 'package:Prism/features/personalized_feed/views/widgets/feed_wall_tile.dart';
import 'package:Prism/features/public_profile/domain/entities/public_profile_entity.dart';
import 'package:Prism/features/public_profile/domain/repositories/public_profile_repository.dart';
import 'package:Prism/features/session/domain/repositories/session_repository.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum _PublicFolderMenuAction { report }

/// Someone else's public folder, read-only: the header with the owner, counts, Follow and Share, then the walls.
class PublicFolderView extends StatefulWidget {
  const PublicFolderView({super.key, required this.folderId, this.cubit, this.source});

  final String folderId;

  /// For tests. The page makes its own otherwise.
  final PublicFolderCubit? cubit;

  /// Explicit navigation source for analytics; falls back to router stack inspection when null.
  final String? source;

  @override
  State<PublicFolderView> createState() => _PublicFolderViewState();
}

class _PublicFolderViewState extends State<PublicFolderView> with WidgetsBindingObserver {
  late final PublicFolderCubit _cubit = widget.cubit ?? getIt<PublicFolderCubit>();
  String _viewerId = app_state.prismUser.id;
  StreamSubscription<PrismUsersV2>? _sessionSubscription;
  bool _tracked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (getIt.isRegistered<SessionRepository>()) {
      _sessionSubscription = getIt<SessionRepository>().watchCurrentUser().listen((user) {
        if (user.id == _viewerId) return;
        _viewerId = user.id;
        unawaited(_load(viewerId: user.id));
      });
    }
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_cubit.load(widget.folderId, viewerId: app_state.prismUser.id, quiet: true));
    }
  }

  @override
  void didUpdateWidget(PublicFolderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folderId == widget.folderId) return;
    _tracked = false;
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sessionSubscription?.cancel());
    if (widget.cubit == null) unawaited(_cubit.close());
    super.dispose();
  }

  Future<void> _load({String? viewerId}) async {
    await _cubit.loadForViewer(widget.folderId, viewerId: viewerId ?? app_state.prismUser.id);
    final PublicFolderEntity? folder = _cubit.state.folder;
    if (!mounted || _tracked || _cubit.state.status != PublicFolderStatus.ready || folder == null) return;
    _tracked = true;
    String resolveFallbackSource() {
      final List<String?> stack = context.router.stack.map((route) => route.name).toList();
      if (stack.contains(FoldersDiscoverRoute.name)) return 'discover';
      if (stack.contains(ProfileRoute.name)) return 'profile';
      if (stack.contains(LibraryRoute.name)) return 'library';
      return 'link';
    }

    final String source = widget.source ?? resolveFallbackSource();
    unawaited(analytics.track(PublicFolderViewedEvent(source: source, itemCount: folder.itemCount)));
  }

  Future<void> _toggleFollow() async {
    PrismHaptics.tap();
    if (!await requireSignedInAction(context) || !mounted) return;
    // The sign-in prompt can succeed before the session stream has reached this page.
    // Refresh the viewer-specific follow state before applying the tap.
    final String viewerId = app_state.prismUser.id;
    final Future<void> baseline = _cubit.loadForViewer(widget.folderId, viewerId: viewerId);
    final int requestRevision = _cubit.requestRevision;
    await baseline;
    if (!mounted || _cubit.requestRevision != requestRevision) return;
    if (app_state.prismUser.id != viewerId) return;
    final AppLocalizations l10n = context.l10n;
    if (!_cubit.isReadyForViewer(viewerId)) {
      toasts.error(l10n.foldersFollowFailed);
      return;
    }
    _viewerId = viewerId;
    final bool following = !_cubit.state.following;
    final PublicFolderFailure? failure = await _cubit.toggleFollow();
    if (!mounted) return;
    if (failure == null) {
      unawaited(analytics.track(FolderFollowChangedEvent(following: following, source: 'folder_page')));
      return;
    }
    unawaited(
      analytics.track(
        FolderManagementActionEvent(
          action: 'follow_failed',
          folderId: widget.folderId,
          reason: failure.refusal?.name ?? 'failed',
        ),
      ),
    );
    toasts.error(switch (failure.refusal) {
      PublicFolderRefusal.unavailable => l10n.foldersUnavailableTitle,
      PublicFolderRefusal.limit => l10n.foldersLimitRefused,
      _ => l10n.foldersFollowFailed,
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return BlocBuilder<PublicFolderCubit, PublicFolderState>(
      bloc: _cubit,
      builder: (context, state) {
        final PublicFolderEntity? folder = state.folder;
        final bool ready = state.status == PublicFolderStatus.ready && folder != null;
        return PrismPage(
          title: ready ? folder.name : l10n.foldersTitle,
          maxContentWidth: double.infinity,
          headerBottom: FolderSaveStatus(folderId: widget.folderId),
          actions: <Widget>[
            if (ready && state.following && state.walls.isNotEmpty)
              PrismIconButton(
                key: const ValueKey<String>('folder-save-open'),
                icon: Icons.download_rounded,
                tooltip: l10n.foldersSaveAll,
                onPressed: () => unawaited(
                  openFolderSave(
                    context,
                    target: FolderSaveTarget(folderId: folder.id, name: folder.name, ownerId: app_state.prismUser.id),
                    walls: folderSaveWallsOfPrism(l10n, state.walls),
                    onStarted: _cubit.recordSave,
                  ),
                ),
              ),
            if (ready)
              PopupMenuButton<_PublicFolderMenuAction>(
                tooltip: l10n.foldersMoreOptions,
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (_) => unawaited(
                  showContentReportSheet(
                    context,
                    contentType: 'folder',
                    targetFirestoreDocId: folder.id,
                    onSubmitted: () => analytics.track(const FolderReportedEvent(source: 'folder_page')),
                  ),
                ),
                itemBuilder: (context) => <PopupMenuEntry<_PublicFolderMenuAction>>[
                  PopupMenuItem<_PublicFolderMenuAction>(
                    value: _PublicFolderMenuAction.report,
                    child: Text(l10n.foldersReport),
                  ),
                ],
              ),
          ],
          body: switch (state.status) {
            PublicFolderStatus.loading => const LoadingCards(useFeedLayout: true),
            PublicFolderStatus.unavailable => GlintState(
              kind: GlintStateKind.empty,
              title: l10n.foldersUnavailableTitle,
              body: l10n.foldersUnavailableBody,
              actionLabel: l10n.wallpaperBrowseWallpapers,
              onAction: () => context.router.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()])),
            ),
            PublicFolderStatus.failure => GlintState(
              kind: GlintStateKind.error,
              title: l10n.foldersLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: () => unawaited(_load()),
            ),
            PublicFolderStatus.ready => _ready(context, state, folder!),
          },
        );
      },
    );
  }

  Widget _ready(BuildContext context, PublicFolderState state, PublicFolderEntity folder) {
    final AppLocalizations l10n = context.l10n;
    final Widget header = PublicFolderHeader(
      folder: folder,
      following: state.following,
      followBusy: state.followBusy,
      onFollow: app_state.prismUser.id == folder.ownerId ? null : () => unawaited(_toggleFollow()),
      source: 'folder_page',
    );
    if (state.walls.isEmpty && folder.sections.isEmpty) {
      return ListView(
        children: <Widget>[
          header,
          GlintState(
            kind: GlintStateKind.empty,
            title: l10n.foldersPublicEmptyTitle,
            body: l10n.foldersPublicEmptyBody,
          ),
        ],
      );
    }
    if (folder.sections.isEmpty) {
      return WallIdsGrid(
        walls: state.walls,
        top: header,
        surface: AnalyticsSurfaceValue.publicFolder,
        sourceContext: 'public_folder_view',
      );
    }
    return _SectionedWalls(folder: folder, state: state, header: header);
  }
}

/// The name of a public folder's owner, read once from their cached public profile. Tapping it opens the profile.
class FolderOwnerLink extends StatefulWidget {
  const FolderOwnerLink({super.key, required this.ownerId, required this.builder});

  final String ownerId;
  final Widget Function(BuildContext context, PublicProfileEntity? owner) builder;

  @override
  State<FolderOwnerLink> createState() => _FolderOwnerLinkState();
}

class _FolderOwnerLinkState extends State<FolderOwnerLink> {
  Future<PublicProfileEntity?>? _profileFuture;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void didUpdateWidget(covariant FolderOwnerLink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId) _loadProfile();
  }

  void _loadProfile() {
    _profileFuture = getIt.isRegistered<PublicProfileRepository>()
        ? getIt<PublicProfileRepository>().fetchProfile(widget.ownerId)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final Future<PublicProfileEntity?>? future = _profileFuture;
    if (future == null) return widget.builder(context, null);
    return FutureBuilder<PublicProfileEntity?>(
      key: ValueKey<String>(widget.ownerId),
      future: future,
      builder: (context, snapshot) => widget.builder(context, snapshot.data),
    );
  }
}

/// The header of a public folder: owner, counts, and Follow and Share. [onFollow] is null for the owner.
class PublicFolderHeader extends StatelessWidget {
  const PublicFolderHeader({
    super.key,
    required this.folder,
    required this.following,
    required this.source,
    this.followBusy = false,
    this.onFollow,
    this.markPublic = false,
  });

  final PublicFolderEntity folder;
  final bool following;
  final bool followBusy;
  final VoidCallback? onFollow;

  /// Where Share was tapped, for analytics.
  final String source;

  /// Shows the owner that others can see this folder.
  final bool markPublic;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return FolderOwnerLink(
      ownerId: folder.ownerId,
      builder: (context, owner) {
        final String ownerName = (owner?.name.trim().isNotEmpty ?? false)
            ? owner!.name.trim()
            : (owner?.username.trim().isNotEmpty ?? false)
            ? '@${owner!.username.trim()}'
            : l10n.accountCreatorFallback;
        void openOwner() => unawaited(context.router.push(ProfileRoute(profileIdentifier: folder.ownerId)));
        return Padding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Semantics(
                container: true,
                button: true,
                label: l10n.foldersByOwner(ownerName),
                excludeSemantics: true,
                onTap: openOwner,
                child: InkWell(
                  borderRadius: BorderRadius.circular(PrismRadius.pill),
                  onTap: openOwner,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: prismTapTarget(context)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        PrismAvatar(url: owner?.profilePhoto, name: ownerName, size: 28),
                        const SizedBox(width: PrismSpace.xs),
                        Flexible(
                          child: Text(
                            l10n.foldersByOwner(ownerName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTextStyles.rowTitle(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: PrismSpace.xs),
              Wrap(
                spacing: PrismSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (markPublic) PrismTag(label: l10n.foldersPublic, icon: Icons.public_rounded),
                  Text(
                    '${l10n.foldersItemCount(folder.itemCount)} · ${l10n.foldersFollowerCount(folder.followerCount)}',
                    style: PrismTextStyles.caption(context),
                  ),
                ],
              ),
              const SizedBox(height: PrismSpace.sm),
              Row(
                children: <Widget>[
                  if (onFollow != null) ...<Widget>[
                    AnimatedSwitcher(
                      duration: context.motion(PrismDurations.fast),
                      child: PrismButton(
                        key: ValueKey<bool>(following),
                        label: following ? l10n.foldersFollowing : l10n.foldersFollow,
                        icon: following ? Icons.check_rounded : Icons.add_rounded,
                        variant: following ? PrismButtonVariant.tonal : PrismButtonVariant.primary,
                        size: PrismButtonSize.compact,
                        onPressed: followBusy ? null : onFollow,
                      ),
                    ),
                    const SizedBox(width: PrismSpace.xs),
                  ],
                  PrismIconButton(
                    icon: Icons.ios_share_rounded,
                    tooltip: l10n.foldersShare,
                    filled: true,
                    size: 40,
                    iconSize: 20,
                    onPressed: () => unawaited(shareFolder(context, folder, ownerName: ownerName, source: source)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The walls of a public folder in its sections, read-only. The tiles are the feed tiles, so a tap opens the detail
/// page and swipes through the walls in the order they show.
class _SectionedWalls extends StatelessWidget {
  const _SectionedWalls({required this.folder, required this.state, required this.header});

  final PublicFolderEntity folder;
  final PublicFolderState state;
  final Widget header;

  @override
  Widget build(BuildContext context) {
    final List<PrismFavouriteWall> walls = <PrismFavouriteWall>[
      for (final PrismWallpaper wall in state.walls) PrismFavouriteWall(id: wall.id, wallpaper: wall),
    ];
    final Map<String, String> sectionOf = <String, String>{
      for (final PrismFavouriteWall wall in walls)
        if (state.sectionOf[wall.id] case final String sectionId) folderItemKey(wall): sectionId,
    };
    final int columns = PrismWallGrid.columns(context);
    final int decodeHeight = gridTileDecodeHeight(context, crossAxisCount: columns);
    List<FavouriteWallEntity>? feedOrder;
    List<FeedItemEntity> feed = const <FeedItemEntity>[];
    return FolderSectionsView(
      sections: folder.sections,
      walls: walls,
      sectionOf: sectionOf,
      top: header,
      gridDelegate: (context) => PrismWallGrid.delegate(
        context,
        footerHeight: favouriteFooterHeight,
        columns: columns,
        spacing: PrismFeedLayout.gridSpacing,
      ),
      tileBuilder: (grid, order, index) {
        if (!identical(order, feedOrder)) {
          feedOrder = order;
          feed = <FeedItemEntity>[
            for (final FavouriteWallEntity wall in order)
              if (wall case PrismFavouriteWall(:final wallpaper)) PrismFeedItem(id: wallpaper.id, wallpaper: wallpaper),
          ];
        }
        return KeyedSubtree(
          key: ValueKey<String>(feed[index].id),
          child: FeedWallTile(
            item: feed[index],
            index: index,
            crossAxisCount: columns,
            memCacheHeight: decodeHeight,
            feed: feed,
            surface: AnalyticsSurfaceValue.publicFolder,
            sourceContext: 'public_folder_view',
          ),
        );
      },
    );
  }
}
