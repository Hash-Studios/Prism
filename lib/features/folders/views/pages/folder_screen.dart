import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/auth/require_signed_in_action.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/auto_rotate/biz/bloc/auto_rotate_bloc.j.dart';
import 'package:Prism/features/auto_rotate/domain/entities/auto_rotate_config.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/folder_save_run.dart';
import 'package:Prism/features/folders/domain/entities/folder_section.dart';
import 'package:Prism/features/folders/domain/entities/public_folder_entity.dart';
import 'package:Prism/features/folders/domain/entities/smart_rule.dart';
import 'package:Prism/features/folders/domain/repositories/public_folders_repository.dart';
import 'package:Prism/features/folders/views/folder_invite.dart';
import 'package:Prism/features/folders/views/folder_sections.dart';
import 'package:Prism/features/folders/views/folders_access.dart';
import 'package:Prism/features/folders/views/widgets/folder_item_sheet.dart';
import 'package:Prism/features/folders/views/widgets/folder_members_row.dart';
import 'package:Prism/features/folders/views/widgets/folder_members_sheet.dart';
import 'package:Prism/features/folders/views/widgets/folder_save_views.dart';
import 'package:Prism/features/folders/views/widgets/folder_sections_view.dart';
import 'package:Prism/features/folders/views/widgets/folder_sheet.dart';
import 'package:Prism/features/folders/views/widgets/public_folder_view.dart';
import 'package:Prism/features/folders/views/widgets/section_suggestions_sheet.dart';
import 'package:Prism/features/folders/views/widgets/smart_folder_sheet.dart';
import 'package:Prism/features/folders/views/widgets/smart_rules_line.dart';
import 'package:Prism/features/hints/domain/feature_hint.dart';
import 'package:Prism/features/hints/views/feature_hint.dart';
import 'package:Prism/features/ios_shortcuts/data/ios_shortcuts_support.dart';
import 'package:Prism/features/ios_shortcuts/data/shortcuts_folders_store.dart';
import 'package:Prism/features/library/views/widgets/offline_chip.dart';
import 'package:Prism/features/wallpaper_detail/views/wallpaper_feed.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum _FolderMenuAction {
  addSection,
  suggestSections,
  select,
  reorderSections,
  rotate,
  rotateDaily,
  invite,
  people,
  visibility,
  rename,
  delete,
}

/// One folder. The owner sees and edits their folder. Anyone else sees its public projection, read-only, or a calm
/// "private or no longer exists" state.
@RoutePage()
class FolderScreen extends StatefulWidget {
  const FolderScreen({super.key, @PathParam('folderId') required this.folderId, this.source});

  final String folderId;
  final String? source;

  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  bool _tracked = false;
  String? _loadingKey;
  bool _iosShortcuts = false;
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) unawaited(_loadIosShortcutsSupport());
  }

  Future<void> _loadIosShortcutsSupport() async {
    final bool supported = await iosSupportsShortcuts();
    if (mounted && supported) setState(() => _iosShortcuts = true);
  }

  @override
  void didUpdateWidget(FolderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The router can reuse this page for another folder, for example a link opened from a folder.
    if (oldWidget.folderId == widget.folderId) return;
    _tracked = false;
    _selecting = false;
    _projection = null;
    unawaited(_load());
  }

  Future<void> _load() async {
    final FoldersBloc bloc = context.read<FoldersBloc>();
    final String ownerId = app_state.prismUser.id;
    final String folderId = widget.folderId;
    final String key = '$ownerId/$folderId';
    if (!app_state.prismUser.loggedIn || ownerId.isEmpty || _loadingKey == key) return;
    _loadingKey = key;
    bool current() =>
        mounted &&
        app_state.prismUser.loggedIn &&
        widget.folderId == folderId &&
        app_state.prismUser.id == ownerId &&
        bloc.state.userId == ownerId;
    try {
      await ensureFoldersLoaded(context);
      if (!current() || bloc.state.status != LoadStatus.success) return;
      await bloc.run((id) => FoldersEvent.folderOpened(folderId: folderId, operationId: id));
      if (!mounted || !current()) return;
      final FolderEntity? folder = bloc.state.folder(folderId);
      if (_tracked || folder == null) return;
      _tracked = true;
      final String source =
          widget.source ?? (context.router.stack.any((route) => route.name == LibraryRoute.name) ? 'library' : 'link');
      unawaited(analytics.track(FolderOpenedEvent(source: source, itemCount: folder.itemCount)));
      if (folder.smartRules case final List<SmartRule> rules) {
        unawaited(
          analytics.track(
            SmartFolderOpenedEvent(ruleKinds: smartRuleKindsForAnalytics(rules), itemCount: folder.itemCount),
          ),
        );
      }
    } finally {
      if (_loadingKey == key) _loadingKey = null;
    }
  }

  String _heroTag(FavouriteWallEntity wall) => prismHeroTag(this, 0, '${wall.source.name}:${wall.id}');

  void _openWall(BuildContext grid, List<FavouriteWallEntity> walls, int index) {
    PrismHaptics.tap();
    unawaited(analytics.track(FolderManagementActionEvent(action: 'wall_opened', folderId: widget.folderId)));
    final FavouriteWallEntity wall = walls[index];
    final List<FavouriteWallEntity> order = walls;
    unawaited(
      context.router.push(
        WallpaperDetailRoute(
          entity: wall.toFeedItem(),
          analyticsSurface: AnalyticsSurfaceValue.favouriteWallpaperView,
          heroTag: _heroTag(wall),
          feed: WallpaperFeed(
            grid: grid,
            indexInGrid: (item) =>
                order.indexWhere((candidate) => candidate.id == item.id && candidate.source == item.source),
            tiles: <WallpaperFeedTile>[
              for (final (int i, FavouriteWallEntity w) in walls.indexed)
                if (w is! LegacyFavouriteWall) (item: w.toFeedItem(), index: i, heroTag: _heroTag(w)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _remove(FavouriteWallEntity wall) async {
    PrismHaptics.impact();
    final FoldersBloc bloc = context.read<FoldersBloc>();
    final String folderId = widget.folderId;
    final String ownerId = app_state.prismUser.id;
    final AppLocalizations l10n = context.l10n;
    final bool confirmed = await showPrismConfirm(
      context,
      title: l10n.foldersRemoveTitle,
      message: l10n.foldersRemoveMessage,
      confirmLabel: l10n.foldersRemoveConfirm,
      destructive: true,
    );
    if (!confirmed ||
        !mounted ||
        widget.folderId != folderId ||
        app_state.prismUser.id != ownerId ||
        bloc.state.userId != ownerId) {
      return;
    }
    final bool ok = await bloc.run((id) => FoldersEvent.itemRemoved(folderId: folderId, wall: wall, operationId: id));
    if (ok) {
      unawaited(
        analytics.track(
          WallRemovedFromFolderEvent(
            wallId: wall.id,
            provider: wall.source.legacyProviderString,
            folderCount: 1,
            source: 'folder_screen',
          ),
        ),
      );
      toasts.success(l10n.foldersRemoved);
    } else {
      toasts.error(l10n.foldersUpdateFailed);
    }
  }

  Future<void> _setPublic(FolderEntity folder, {required bool isPublic}) async {
    final FoldersBloc bloc = context.read<FoldersBloc>();
    final AppLocalizations l10n = context.l10n;
    if (!await requireAccountAction(context) || !mounted) return;
    final bool confirmed = await showPrismConfirm(
      context,
      title: isPublic ? l10n.foldersMakePublicTitle : l10n.foldersMakePrivateTitle,
      message: isPublic
          ? l10n.foldersMakePublicMessage
          : folder.editors.isNotEmpty
          ? l10n.foldersMakePrivateMessageShared
          : l10n.foldersMakePrivateMessage,
      confirmLabel: isPublic ? l10n.foldersMakePublic : l10n.foldersMakePrivate,
    );
    if (!confirmed || !mounted || app_state.prismUser.id != folder.ownerId || bloc.state.userId != folder.ownerId) {
      return;
    }
    final bool ok = await bloc.run(
      (id) => FoldersEvent.visibilityRequested(folderId: folder.id, isPublic: isPublic, operationId: id),
    );
    if (!mounted) return;
    if (ok) {
      unawaited(analytics.track(FolderVisibilityChangedEvent(isPublic: isPublic, source: 'folder_menu')));
      if (isPublic && folder.smartRules != null) {
        unawaited(
          analytics.track(SmartFolderMadePublicEvent(ruleKinds: smartRuleKindsForAnalytics(folder.smartRules!))),
        );
      }
      toasts.success(isPublic ? l10n.foldersMadePublic : l10n.foldersMadePrivate);
      setState(() => _projection = null);
      return;
    }
    final Object? failure = bloc.state.failure;
    final PublicFolderRefusal? refusal = failure is PublicFolderFailure ? failure.refusal : null;
    unawaited(
      analytics.track(
        FolderManagementActionEvent(
          action: 'visibility_failed',
          folderId: folder.id,
          reason: refusal?.name ?? 'failed',
        ),
      ),
    );
    toasts.error(switch (refusal) {
      PublicFolderRefusal.name => l10n.foldersPublicNameRefused,
      PublicFolderRefusal.hidden => l10n.foldersHiddenRefused,
      PublicFolderRefusal.limit => l10n.foldersLimitRefused,
      _ => l10n.foldersUpdateFailed,
    });
  }

  /// The projection of the user's own public folder, for its follower count and share image.
  Future<Result<PublicFolderEntity?>>? _projection;

  Future<Result<PublicFolderEntity?>> _projectionOf(FolderEntity folder) =>
      _projection ??= getIt<PublicFoldersRepository>().fetchFolder(folder.id);

  Future<void> _onMenu(_FolderMenuAction action, FolderEntity folder) async {
    final FoldersBloc bloc = context.read<FoldersBloc>();
    final AppLocalizations l10n = context.l10n;
    switch (action) {
      case _FolderMenuAction.addSection:
        await addFolderSection(context, folder, source: 'folder_menu');
      case _FolderMenuAction.suggestSections:
        final FoldersState state = bloc.state;
        await showSectionSuggestionsSheet(
          context,
          folder: folder,
          walls: state.items[folder.id] ?? const <FavouriteWallEntity>[],
          sectionOf: state.itemSections[folder.id] ?? const <String, String>{},
        );
      case _FolderMenuAction.select:
        setState(() => _selecting = true);
      case _FolderMenuAction.reorderSections:
        await showReorderSectionsSheet(context, folder);
      case _FolderMenuAction.rotate:
        unawaited(analytics.track(AutoRotateFolderTappedEvent(itemCountBucket: folderCountBucket(folder.itemCount))));
        unawaited(context.router.push(AutoRotateRoute(folderId: folder.id, folderName: folder.name)));
      case _FolderMenuAction.rotateDaily:
        if (app_state.prismUser.id != folder.ownerId || bloc.state.userId != folder.ownerId) return;
        final StackRouter router = context.router;
        await ShortcutsFoldersStore.setRotationFolder(folder.id);
        unawaited(
          analytics.track(
            IosRotationFolderSetEvent(source: 'folder_menu', itemCountBucket: folderCountBucket(folder.itemCount)),
          ),
        );
        unawaited(router.push(IosShortcutsGuideRoute(source: 'folder_menu')));
      case _FolderMenuAction.invite:
        await inviteToFolder(context, folder, source: 'folder_menu');
      case _FolderMenuAction.people:
        final bool left = await showFolderMembersSheet(context, folder);
        if (left && mounted) await context.router.maybePop();
      case _FolderMenuAction.visibility:
        await _setPublic(folder, isPublic: !folder.isPublic);
      case _FolderMenuAction.rename:
        final String? name = await showFolderNameSheet(
          context,
          title: l10n.foldersRenameTitle,
          actionLabel: l10n.foldersRename,
          initialName: folder.name,
        );
        if (name == null ||
            name == folder.name ||
            !mounted ||
            app_state.prismUser.id != folder.ownerId ||
            bloc.state.userId != folder.ownerId) {
          return;
        }
        final bool ok = await bloc.run(
          (id) => FoldersEvent.renameRequested(folderId: folder.id, name: name, operationId: id),
        );
        if (ok) {
          unawaited(analytics.track(FolderManagementActionEvent(action: 'renamed', folderId: folder.id)));
        } else {
          toasts.error(l10n.foldersUpdateFailed);
        }
      case _FolderMenuAction.delete:
        final bool confirmed = await showPrismConfirm(
          context,
          title: l10n.foldersDeleteTitle(folder.name),
          message: folder.editors.isNotEmpty ? l10n.foldersDeleteSharedMessage : l10n.foldersDeleteMessage,
          confirmLabel: l10n.foldersDeleteConfirm,
          destructive: true,
        );
        if (!confirmed) {
          unawaited(analytics.track(FolderManagementActionEvent(action: 'delete_cancelled', folderId: folder.id)));
          return;
        }
        if (!mounted || app_state.prismUser.id != folder.ownerId || bloc.state.userId != folder.ownerId) {
          return;
        }
        final StackRouter router = context.router;
        final Future<bool> deleting = bloc.run(
          (id) => FoldersEvent.deleteRequested(folderId: folder.id, operationId: id),
        );
        unawaited(router.maybePop());
        final bool ok = await deleting;
        if (!ok) {
          toasts.error(l10n.foldersUpdateFailed);
          return;
        }
        unawaited(analytics.track(FolderManagementActionEvent(action: 'deleted', folderId: folder.id)));
        toasts.success(l10n.foldersDeleted);
    }
  }

  void _onWallMenu(FolderEntity? folder, FoldersState state, FavouriteWallEntity wall) {
    // The server owns the walls of a smart folder.
    if (folder?.isSmart ?? false) return;
    if (folder == null || (folder.editors.isEmpty && folder.sections.isEmpty && folder.isOwnedBy(state.userId))) {
      unawaited(_remove(wall));
      return;
    }
    unawaited(
      showFolderItemSheet(context, folder, wall, sectionId: state.itemSections[folder.id]?[folderItemKey(wall)]),
    );
  }

  Future<void> _saveAll(FolderEntity folder, List<FavouriteWallEntity> walls) => openFolderSave(
    context,
    target: FolderSaveTarget(folderId: folder.id, name: folder.name, ownerId: app_state.prismUser.id),
    walls: folderSaveWallsOfFavourites(context.l10n, walls),
  );

  Widget _body(BuildContext context, FoldersState state, FolderEntity? folder) {
    if (state.userId != app_state.prismUser.id) return const LoadingCards();
    final Widget grid = _grid(context, state, folder);
    if (folder == null || !folder.isPublic || state.itemsStatus[widget.folderId] != LoadStatus.success) return grid;
    return Column(
      children: <Widget>[
        FutureBuilder<Result<PublicFolderEntity?>>(
          future: _projectionOf(folder),
          builder: (context, snapshot) {
            final PublicFolderEntity? projection = snapshot.data?.data;
            if (projection == null) return const SizedBox.shrink();
            return PublicFolderHeader(folder: projection, following: false, source: 'owner_folder', markPublic: true);
          },
        ),
        Expanded(child: grid),
      ],
    );
  }

  /// Keeps a message scrollable, so a tall header or large text never clips it.
  Widget _message(Widget child) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(child: child),
      ),
    ),
  );

  Widget _grid(BuildContext context, FoldersState state, FolderEntity? folder) {
    final AppLocalizations l10n = context.l10n;
    final LoadStatus? status = state.itemsStatus[widget.folderId];
    final List<FavouriteWallEntity>? walls = state.items[widget.folderId];
    if (state.status == LoadStatus.failure || status == LoadStatus.failure) {
      return _message(
        GlintState(
          kind: GlintStateKind.error,
          title: l10n.foldersLoadError,
          body: l10n.wallpaperCheckConnection,
          actionLabel: l10n.wallpaperTryAgain,
          onAction: () => unawaited(_load()),
        ),
      );
    }
    if (status == LoadStatus.success && (folder == null || walls == null)) {
      return _message(
        GlintState(
          kind: GlintStateKind.empty,
          title: l10n.foldersNotFoundTitle,
          body: l10n.foldersNotFoundBody,
          actionLabel: l10n.wallpaperBrowseWallpapers,
          onAction: () => context.router.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()])),
        ),
      );
    }
    if (walls == null) return const LoadingCards();
    if (walls.isEmpty && folder != null && folder.isSmart) {
      return _message(
        GlintState(
          kind: GlintStateKind.empty,
          title: l10n.foldersSmartEmptyTitle,
          body: l10n.foldersSmartEmptyBody,
          actionLabel: folder.isOwnedBy(state.userId) ? l10n.foldersSmartEditRules : null,
          onAction: folder.isOwnedBy(state.userId)
              ? () => unawaited(showSmartFolderSheet(context, folder: folder))
              : null,
        ),
      );
    }
    if (walls.isEmpty && (folder?.sections.isEmpty ?? true)) {
      return _message(
        GlintState(
          kind: GlintStateKind.empty,
          title: l10n.foldersEmptyTitle,
          body: l10n.foldersEmptyBody,
          actionLabel: l10n.wallpaperBrowseWallpapers,
          onAction: () => context.router.navigate(const DashboardRoute(children: <PageRouteInfo>[HomeTabRoute()])),
        ),
      );
    }
    if (folder == null) return const LoadingCards();
    return FolderSectionsView(
      key: ValueKey<String>('${state.userId}/${folder.id}'),
      sections: folder.sections,
      folder: folder,
      walls: walls,
      sectionOf: state.itemSections[folder.id] ?? const <String, String>{},
      canOrganize: folder.roleOf(state.userId) != null && !folder.isSmart,
      heroTag: _heroTag,
      onOpen: _openWall,
      onMenu: (wall) => _onWallMenu(folder, state, wall),
      onSaveSection: (FolderSection section, List<FavouriteWallEntity> sectionWalls) =>
          unawaited(_saveAll(folder, sectionWalls)),
      selecting: _selecting,
      onSelectingDone: () => setState(() => _selecting = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FoldersBloc, FoldersState>(
      listenWhen: (previous, current) =>
          previous.userId != current.userId ||
          (previous.status != current.status && current.status == LoadStatus.success),
      listener: (context, state) {
        if (app_state.prismUser.loggedIn &&
            state.userId.isNotEmpty &&
            state.userId == app_state.prismUser.id &&
            !state.itemsStatus.containsKey(widget.folderId)) {
          unawaited(_load());
        }
      },
      buildWhen: (previous, current) =>
          previous.userId != current.userId ||
          previous.status != current.status ||
          previous.folder(widget.folderId) != current.folder(widget.folderId) ||
          previous.items[widget.folderId] != current.items[widget.folderId] ||
          previous.itemsStatus[widget.folderId] != current.itemsStatus[widget.folderId] ||
          previous.itemSections[widget.folderId] != current.itemSections[widget.folderId],
      builder: (context, state) {
        // A guest has no folders of their own, so a folder link shows its public projection, if it has one.
        if (!app_state.prismUser.loggedIn || app_state.prismUser.id.isEmpty) {
          return PublicFolderView(folderId: widget.folderId, source: widget.source);
        }
        final FolderEntity? folder = state.userId == app_state.prismUser.id && state.userId.isNotEmpty
            ? state.folder(widget.folderId)
            : null;
        // Not one of the user's folders: show its public projection, if it has one.
        if (folder == null &&
            app_state.prismUser.id.isNotEmpty &&
            state.userId == app_state.prismUser.id &&
            state.itemsStatus[widget.folderId] == LoadStatus.success) {
          return PublicFolderView(folderId: widget.folderId, source: widget.source);
        }
        final bool android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
        final bool rotating =
            android &&
            folder != null &&
            context.select<AutoRotateBloc, bool>(
              (bloc) =>
                  bloc.state.config.enabled &&
                  bloc.state.config.source == AutoRotateSource.folder &&
                  bloc.state.config.folderId == widget.folderId,
            );
        final String userId = state.userId;
        final bool owner = folder?.isOwnedBy(userId) ?? false;
        final bool smart = folder?.isSmart ?? false;
        final bool showMembers = folder != null && !smart && (owner || folder.editors.isNotEmpty);
        final bool hasWalls = state.items[widget.folderId]?.isNotEmpty ?? false;
        return PrismPage(
          title: folder?.name ?? context.l10n.foldersTitle,
          maxContentWidth: double.infinity,
          headerBottom: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (rotating)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.xs),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Tooltip(
                      message: context.l10n.foldersRotatingDescription,
                      excludeFromSemantics: true,
                      child: Semantics(
                        label: context.l10n.foldersRotatingDescription,
                        excludeSemantics: true,
                        child: PrismTag(
                          label: context.l10n.foldersRotating,
                          icon: Icons.autorenew_rounded,
                          tone: PrismTone.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              if (folder?.smartRules case final List<SmartRule> rules)
                SmartRulesLine(
                  rules: rules,
                  onEdit: owner ? () => unawaited(showSmartFolderSheet(context, folder: folder)) : null,
                ),
              if (showMembers)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FolderMembersRow(folder: folder, userId: userId),
                  ),
                ),
              FolderSaveStatus(folderId: widget.folderId),
            ],
          ),
          actions: <Widget>[
            const OfflineChip(),
            if (folder != null && (state.items[widget.folderId]?.isNotEmpty ?? false))
              PrismIconButton(
                key: const ValueKey<String>('folder-save-open'),
                icon: Icons.download_rounded,
                tooltip: context.l10n.foldersSaveAll,
                onPressed: () => unawaited(_saveAll(folder, state.items[widget.folderId]!)),
              ),
            if (folder != null)
              FeatureHint(
                id: HintId.folderSections,
                enabled:
                    folder.roleOf(userId) != null &&
                    !smart &&
                    hasWalls &&
                    folder.sections.isEmpty &&
                    folder.itemCount >= 12,
                child: PopupMenuButton<_FolderMenuAction>(
                  tooltip: context.l10n.foldersMoreOptions,
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (action) => unawaited(_onMenu(action, folder)),
                  itemBuilder: (context) => <PopupMenuEntry<_FolderMenuAction>>[
                    if (folder.roleOf(userId) != null && !smart) ...<PopupMenuEntry<_FolderMenuAction>>[
                      if (folder.sections.length < folderMaxSections)
                        PopupMenuItem<_FolderMenuAction>(
                          value: _FolderMenuAction.addSection,
                          child: Text(context.l10n.foldersSectionAdd),
                        ),
                      if (hasWalls)
                        PopupMenuItem<_FolderMenuAction>(
                          value: _FolderMenuAction.suggestSections,
                          child: Text(context.l10n.foldersSectionSuggest),
                        ),
                      if (hasWalls && folder.sections.isNotEmpty)
                        PopupMenuItem<_FolderMenuAction>(
                          value: _FolderMenuAction.select,
                          child: Text(context.l10n.foldersSectionSelect),
                        ),
                      if (folder.sections.length > 1)
                        PopupMenuItem<_FolderMenuAction>(
                          value: _FolderMenuAction.reorderSections,
                          child: Text(context.l10n.foldersSectionReorder),
                        ),
                      const PopupMenuDivider(),
                    ],
                    if (android && owner)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.rotate,
                        child: Text(context.l10n.foldersRotateThisFolder),
                      ),
                    if (_iosShortcuts && owner)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.rotateDaily,
                        child: Text(context.l10n.foldersRotateDaily),
                      ),
                    if (owner && !smart)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.invite,
                        child: Text(context.l10n.foldersInvite),
                      ),
                    if (!smart && (!owner || folder.editors.isNotEmpty))
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.people,
                        child: Text(context.l10n.foldersPeople),
                      ),
                    if (owner)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.visibility,
                        child: Text(folder.isPublic ? context.l10n.foldersMakePrivate : context.l10n.foldersMakePublic),
                      ),
                    if (owner)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.rename,
                        child: Text(context.l10n.foldersRename),
                      ),
                    if (owner)
                      PopupMenuItem<_FolderMenuAction>(
                        value: _FolderMenuAction.delete,
                        child: Text(
                          context.l10n.foldersDelete,
                          style: PrismTextStyles.body(context).copyWith(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                  ],
                ),
              ),
          ],
          body: _body(context, state, folder),
        );
      },
    );
  }
}
