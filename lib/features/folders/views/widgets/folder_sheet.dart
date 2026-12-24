import 'dart:async';
import 'dart:math' as math;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/analytics/trackers/dwell_tracker.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/haptics/prism_haptics.dart';
import 'package:Prism/core/persistence/data_sources/favorites_local_data_source.dart';
import 'package:Prism/core/personalization/taste_signals.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/status.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/sign_in_prompt.dart';
import 'package:Prism/features/favourite_walls/domain/entities/favourite_wall_entity.dart';
import 'package:Prism/features/favourite_walls/views/favourite_walls_bloc_adapter.dart';
import 'package:Prism/features/folders/biz/bloc/folders_bloc.j.dart';
import 'package:Prism/features/folders/domain/entities/folder_entity.dart';
import 'package:Prism/features/folders/views/folders_access.dart';
import 'package:Prism/features/folders/views/widgets/folder_cover.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens the folder picker for [wall]. Guests see the sign-in prompt instead.
///
/// Completes when the save ends: true when it worked, false when it failed, null when the user changed nothing.
Future<bool?> showFolderSheet(BuildContext context, FavouriteWallEntity wall) async {
  PrismHaptics.tap();
  final bool startedAsGuest = app_state.prismUser.id.isEmpty;
  if (startedAsGuest) {
    unawaited(analytics.track(FolderSheetActionEvent(action: 'guest_prompt', wallId: wall.id)));
  }
  Future<bool>? save;
  await showPrismSheet<void>(
    context,
    routeName: startedAsGuest ? 'folder_sign_in_sheet' : 'folder_sheet',
    detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
    dismissKeyboardOnDrag: true,
    builder: (sheetContext) {
      if (app_state.prismUser.id.isEmpty) {
        return PrismSheetBody(
          title: sheetContext.l10n.foldersAddToFolder,
          child: SignInPrompt(feature: sheetContext.l10n.foldersSignInFeature),
        );
      }
      return FolderSheet(wall: wall, onSaving: (pending) => save = pending);
    },
  );
  return save;
}

/// Asks for a folder name. Returns the trimmed name, or null when the user closes the sheet.
Future<String?> showFolderNameSheet(
  BuildContext context, {
  required String title,
  required String actionLabel,
  String initialName = '',
  String? hint,
  int maxLength = folderNameMaxLength,
  String? Function(String raw) normalize = normalizeFolderName,
}) {
  return showPrismSheet<String>(
    context,
    routeName: 'folder_name_sheet',
    detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
    dismissKeyboardOnDrag: true,
    builder: (_) => _FolderNameSheet(
      title: title,
      actionLabel: actionLabel,
      initialName: initialName,
      hint: hint,
      maxLength: maxLength,
      normalize: normalize,
    ),
  );
}

enum _FolderSheetPage { folders, create }

/// The Add to folder sheet. Page one ticks folders and commits them on Done in one save. Page two names a new folder
/// and creates it at once, then goes back to page one with that folder first and ticked.
class FolderSheet extends StatefulWidget {
  const FolderSheet({super.key, required this.wall, this.onSaving});

  final FavouriteWallEntity wall;

  /// Gets the save that Done started. The sheet closes before the save ends.
  final ValueChanged<Future<bool>>? onSaving;

  @override
  State<FolderSheet> createState() => _FolderSheetState();
}

class _FolderSheetState extends State<FolderSheet> {
  final TextEditingController _name = TextEditingController();
  final String _ownerId = app_state.prismUser.id;
  bool _closing = false;
  bool _loading = false;
  _FolderSheetPage _page = _FolderSheetPage.folders;

  /// The ticks the user changed, by folder id. A folder not here keeps the tick the wall's membership gives it.
  final Map<String, bool> _ticks = <String, bool>{};

  /// Folders made in this sheet, newest first. They show above the other folders.
  final List<String> _createdIds = <String>[];
  String? _createError;
  final LifecycleDwellSession _dwell = LifecycleDwellSession();
  bool _savedOnExit = false;

  String get _key => folderItemKey(widget.wall);

  @override
  void initState() {
    super.initState();
    _dwell
      ..attach()
      ..start();
    unawaited(analytics.track(FolderSheetActionEvent(action: 'opened', wallId: widget.wall.id)));
    _name.addListener(_nameChanged);
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading || _closing) return;
    final FoldersBloc bloc = context.read<FoldersBloc>();
    setState(() => _loading = true);
    try {
      await ensureFoldersLoaded(context);
      if (mounted &&
          !_closing &&
          app_state.prismUser.id == _ownerId &&
          bloc.state.userId == _ownerId &&
          bloc.state.status == LoadStatus.success) {
        await bloc.run((id) => FoldersEvent.membershipRequested(wall: widget.wall, operationId: id));
      }
    } finally {
      if (mounted && !_closing) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    if (!_savedOnExit) {
      unawaited(
        analytics.track(
          FolderSheetActionEvent(action: 'dismissed', wallId: widget.wall.id, durationMs: _dwell.finish()),
        ),
      );
    }
    _dwell.dispose();
    _name.dispose();
    super.dispose();
  }

  void _nameChanged() => setState(() => _createError = null);

  bool _canEdit(FolderEntity folder) => !folder.isSmart && folder.roleOf(_ownerId) != null;

  Set<String> _current(FoldersState state) {
    final Set<String> selected = <String>{...?state.membership[_key]};
    for (final FolderEntity folder in state.folders.where(_canEdit)) {
      switch (_ticks[folder.id]) {
        case true:
          selected.add(folder.id);
        case false:
          selected.remove(folder.id);
        case null:
          break;
      }
    }
    return selected;
  }

  bool _ready(FoldersState state) =>
      !_loading && state.status == LoadStatus.success && state.membershipStatus[_key] == LoadStatus.success;

  void _toggle(FoldersState state, String folderId) {
    PrismHaptics.selection();
    final bool checked = _ticks[folderId] ?? (state.membership[_key]?.contains(folderId) ?? false);
    setState(() => _ticks[folderId] = !checked);
  }

  bool _isOwner(FoldersBloc bloc) => app_state.prismUser.id == _ownerId && bloc.state.userId == _ownerId;

  void _close() {
    if (_closing) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _closing = true;
    if (route.isCurrent) {
      route.navigator!.pop();
    } else {
      route.navigator!.removeRoute(route);
    }
  }

  void _showPage(_FolderSheetPage page) {
    if (page == _FolderSheetPage.folders) FocusScope.of(context).unfocus();
    setState(() {
      _page = page;
      _createError = null;
    });
  }

  void _create() {
    final String? name = normalizeFolderName(_name.text);
    if (name == null || _closing || _page != _FolderSheetPage.create) return;
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    final FoldersBloc bloc = context.read<FoldersBloc>();
    if (!_isOwner(bloc)) {
      _close();
      return;
    }
    final AppLocalizations l10n = context.l10n;
    final String folderId = newFolderId();
    final Future<bool> pending = bloc.run(
      (id) => FoldersEvent.createRequested(name: name, folderId: folderId, operationId: id),
    );
    PrismHaptics.success();
    _name.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _createdIds.insert(0, folderId);
      _ticks[folderId] = true;
      _page = _FolderSheetPage.folders;
      _createError = null;
    });
    unawaited(_reconcileCreate(pending, bloc: bloc, route: route, folderId: folderId, name: name, l10n: l10n));
  }

  Future<void> _reconcileCreate(
    Future<bool> pending, {
    required FoldersBloc bloc,
    required ModalRoute<Object?> route,
    required String folderId,
    required String name,
    required AppLocalizations l10n,
  }) async {
    final bool ok = await pending;
    if (ok) {
      unawaited(analytics.track(const FolderCreatedEvent(source: 'sheet', withWall: false)));
      return;
    }
    unawaited(analytics.track(FolderSheetActionEvent(action: 'create_failed', wallId: widget.wall.id)));
    if (!mounted || _closing || !route.isActive) {
      if (_isOwner(bloc)) toasts.error(l10n.foldersCreateFailed);
      return;
    }
    if (!_isOwner(bloc)) {
      _close();
      return;
    }
    PrismHaptics.error();
    _name.text = name;
    _name.selection = TextSelection.collapsed(offset: name.length);
    setState(() {
      _createdIds.remove(folderId);
      _ticks.remove(folderId);
      _page = _FolderSheetPage.create;
      _createError = l10n.foldersCreateFailed;
    });
  }

  void _done() {
    if (_closing || _page != _FolderSheetPage.folders || ModalRoute.of(context)?.isCurrent != true) return;
    final FoldersBloc bloc = context.read<FoldersBloc>();
    final FoldersState state = bloc.state;
    if (!_isOwner(bloc)) {
      _close();
      return;
    }
    if (!_ready(state)) return;
    final Set<String> initial = state.membership[_key] ?? const <String>{};
    final Set<String> selected = _current(state);
    final int added = selected.difference(initial).length;
    final int removed = initial.difference(selected).length;
    final bool changed = added > 0 || removed > 0;
    final FavouriteWallsAdapter favourites = context.favouriteWallsAdapter(listen: false);
    final AppLocalizations l10n = context.l10n;
    if (changed) {
      _savedOnExit = true;
      unawaited(
        analytics.track(
          FolderSheetActionEvent(action: 'submitted', wallId: widget.wall.id, durationMs: _dwell.finish()),
        ),
      );
    }
    _close();
    if (!changed) return;
    final Future<bool> save = _save(
      bloc,
      favourites,
      l10n,
      wall: widget.wall,
      selected: selected,
      added: added,
      removed: removed,
    );
    final ValueChanged<Future<bool>>? onSaving = widget.onSaving;
    if (onSaving == null) {
      unawaited(save);
    } else {
      onSaving(save);
    }
  }

  Future<bool> _save(
    FoldersBloc bloc,
    FavouriteWallsAdapter favourites,
    AppLocalizations l10n, {
    required FavouriteWallEntity wall,
    required Set<String> selected,
    required int added,
    required int removed,
  }) async {
    // Favourite first, so a saved folder item always has its favourite.
    if (added > 0) {
      final bool favourited = await _favourite(favourites, wall);
      if (!_isOwner(bloc)) return false;
      if (!favourited) {
        unawaited(analytics.track(FolderSheetActionEvent(action: 'save_failed', wallId: wall.id)));
        toasts.error(l10n.foldersSaveFailed);
        return false;
      }
    }
    final bool ok = await bloc.run(
      (id) => FoldersEvent.saveRequested(wall: wall, folderIds: selected, operationId: id),
    );
    if (!_isOwner(bloc)) return false;
    if (!ok) {
      unawaited(analytics.track(FolderSheetActionEvent(action: 'save_failed', wallId: wall.id)));
      toasts.error(l10n.foldersSaveFailed);
      return false;
    }
    if (added > 0) {
      unawaited(
        analytics.track(
          WallSavedToFolderEvent(wallId: wall.id, provider: wall.source.legacyProviderString, folderCount: added),
        ),
      );
      final TasteSignal? signal = _folderAddSignal(wall);
      if (signal != null && getIt.isRegistered<TasteSignalStore>()) {
        unawaited(getIt<TasteSignalStore>().record(signal));
      }
    }
    if (removed > 0) {
      unawaited(
        analytics.track(
          WallRemovedFromFolderEvent(
            wallId: wall.id,
            provider: wall.source.legacyProviderString,
            folderCount: removed,
            source: 'sheet',
          ),
        ),
      );
    }
    toasts.success(added > 0 ? l10n.foldersSavedToCount(added) : l10n.foldersUpdated);
    return true;
  }

  /// Saving to a folder also favourites the wall. Removing it from a folder leaves the favourite alone.
  /// A later folder write failure keeps the favourite.
  Future<bool> _favourite(FavouriteWallsAdapter favourites, FavouriteWallEntity wall) async {
    if (app_state.prismUser.id != _ownerId) return false;
    if (getIt<FavoritesLocalDataSource>().isWallFavourite(_ownerId, wall.key)) return true;
    try {
      return await favourites.favCheck(wall, desired: true);
    } catch (error, stackTrace) {
      logger.w('Favourite before a folder save failed', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// The folders the user can put a wall in: their own and the ones they edit. A smart folder fills itself from
  /// rules, so it is never a save target. Folders made in this sheet come first.
  List<FolderEntity> _targets(FoldersState state) {
    final List<FolderEntity> targets = state.folders.where(_canEdit).toList();
    final List<FolderEntity> created = <FolderEntity>[
      for (final String id in _createdIds) ?targets.where((folder) => folder.id == id).firstOrNull,
    ];
    return <FolderEntity>[...created, ...targets.where((folder) => !_createdIds.contains(folder.id))];
  }

  List<Widget> _rows(BuildContext context, FoldersState state) {
    final AppLocalizations l10n = context.l10n;
    if (state.status == LoadStatus.failure || state.membershipStatus[_key] == LoadStatus.failure) {
      return <Widget>[
        PrismInlineState(
          icon: Icons.cloud_off_rounded,
          title: l10n.foldersSaveFailed,
          actionLabel: l10n.wallpaperTryAgain,
          onAction: () => unawaited(_load()),
        ),
      ];
    }
    if (!_ready(state)) return <Widget>[SizedBox(height: 3 * 64, child: PrismSkeleton.rows(rows: 3))];
    final Set<String> selected = _current(state);
    final List<FolderEntity> targets = _targets(state);
    return <Widget>[
      PrismRow(
        key: const ValueKey<String>('create-folder'),
        title: l10n.foldersCreateNewFolder,
        subtitle: l10n.foldersCreateNewFolderSubtitle,
        padding: _rowPadding,
        leading: const _CreateFolderTile(),
        onTap: () {
          PrismHaptics.tap();
          _showPage(_FolderSheetPage.create);
        },
      ),
      if (targets.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: PrismSpace.sm),
          child: Text(l10n.foldersPickerEmpty, style: PrismTextStyles.caption(context)),
        ),
      for (final FolderEntity folder in targets)
        FolderCheckRow(
          key: ValueKey<String>(folder.id),
          title: folder.name,
          covers: folder.covers,
          checked: selected.contains(folder.id),
          onTap: () => _toggle(state, folder.id),
        ),
    ];
  }

  Widget _foldersPage(BuildContext context, FoldersState state) {
    final AppLocalizations l10n = context.l10n;
    return Column(
      key: const ValueKey<_FolderSheetPage>(_FolderSheetPage.folders),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
            child: _FadeBottom(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(top: PrismSpace.xs, bottom: _FadeBottom.height),
                children: _rows(context, state),
              ),
            ),
          ),
        ),
        Padding(
          padding: PrismBottomSheet.actionsPadding,
          child: PrismButton(label: l10n.coreDone, expand: true, onPressed: _ready(state) ? _done : null),
        ),
      ],
    );
  }

  Widget _createPage(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool hasName = normalizeFolderName(_name.text) != null;
    return Column(
      key: const ValueKey<_FolderSheetPage>(_FolderSheetPage.create),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(PrismSpace.xl, PrismSpace.md, PrismSpace.xl, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(l10n.foldersNewFolderHelp, style: PrismTextStyles.body(context).copyWith(height: 1.4)),
                const SizedBox(height: PrismSpace.md),
                PrismTextField(
                  controller: _name,
                  hint: l10n.foldersNameHint,
                  autofocus: true,
                  error: _createError,
                  inputFormatters: <TextInputFormatter>[LengthLimitingTextInputFormatter(folderNameMaxLength)],
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _create(),
                  suffix: _name.text.isEmpty
                      ? null
                      : PrismIconButton(
                          icon: Icons.cancel_rounded,
                          tooltip: l10n.foldersClearName,
                          iconSize: 20,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          onPressed: _name.clear,
                        ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: PrismBottomSheet.actionsPadding.copyWith(top: PrismSpace.md),
          child: PrismButton(
            label: l10n.foldersCreateFolder,
            expand: true,
            haptic: false,
            onPressed: hasName ? _create : null,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final Duration duration = context.motion(PrismDurations.base);
    final bool onCreate = _page == _FolderSheetPage.create;
    return BlocConsumer<FoldersBloc, FoldersState>(
      listenWhen: (previous, current) =>
          previous.userId != current.userId ||
          (current.status == LoadStatus.success &&
              previous.membershipStatus[_key] != null &&
              current.membershipStatus[_key] == null),
      listener: (context, state) {
        if (state.userId != _ownerId) {
          _close();
        } else if (state.status == LoadStatus.success && state.membershipStatus[_key] == null) {
          unawaited(_load());
        }
      },
      builder: (context, state) => Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _FolderSheetHeader(
              title: onCreate ? l10n.foldersNewFolder : l10n.foldersAddToFolder,
              subpage: onCreate,
              onBack: onCreate ? () => _showPage(_FolderSheetPage.folders) : null,
              onClose: _close,
            ),
            Flexible(
              child: AnimatedSize(
                duration: duration,
                curve: PrismCurves.sheet,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: duration,
                  switchInCurve: PrismCurves.enter,
                  switchOutCurve: PrismCurves.exit,
                  layoutBuilder: (current, previous) =>
                      Stack(alignment: Alignment.topCenter, children: <Widget>[...previous, ?current]),
                  transitionBuilder: (child, animation) {
                    final bool incoming = child.key == ValueKey<_FolderSheetPage>(_page);
                    final bool forward = _page == _FolderSheetPage.create;
                    final double dx = incoming == forward ? 0.25 : -0.25;
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: onCreate ? _createPage(context) : _foldersPage(context, state),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const EdgeInsets _rowPadding = EdgeInsets.symmetric(horizontal: PrismSpace.xl, vertical: PrismSpace.xs);

/// The drag handle, the title row and a thin divider. Page one puts the title on the left; page two adds a back
/// button and centres the title.
class _FolderSheetHeader extends StatelessWidget {
  const _FolderSheetHeader({required this.title, required this.onClose, this.subpage = false, this.onBack});

  final String title;
  final VoidCallback onClose;
  final bool subpage;

  /// Null disables the back button, while the folder is being created.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    PrismIconButton button(IconData icon, String tooltip, VoidCallback? onPressed) => PrismIconButton(
      icon: icon,
      tooltip: tooltip,
      filled: true,
      size: PrismBottomSheet.closeButtonSize,
      iconSize: 20,
      onPressed: onPressed,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: Container(
            margin: const EdgeInsets.only(top: 6, bottom: 4),
            width: PrismBottomSheet.dragHandleWidth,
            height: PrismBottomSheet.dragHandleHeight,
            decoration: BoxDecoration(
              color: cs.onSurface.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(PrismBottomSheet.dragHandleRadius),
            ),
          ),
        ),
        Padding(
          padding: PrismBottomSheet.headerPadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: PrismBottomSheet.headerRowHeight),
            child: Row(
              children: <Widget>[
                if (subpage) ...<Widget>[
                  button(Icons.arrow_back_rounded, context.l10n.coreBack, onBack),
                  const SizedBox(width: PrismSpace.xs),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      textAlign: subpage ? TextAlign.center : TextAlign.start,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTextStyles.cardTitle(context),
                    ),
                  ),
                ),
                const SizedBox(width: PrismSpace.xs),
                button(Icons.close_rounded, context.l10n.actionClose, () {
                  PrismHaptics.tap();
                  onClose();
                }),
              ],
            ),
          ),
        ),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: PrismSpace.xl),
          color: cs.onSurface.withValues(alpha: 0.08),
        ),
      ],
    );
  }
}

/// Fades the last [height] of its child, so a list reads as scrolling under the button below it.
class _FadeBottom extends StatelessWidget {
  const _FadeBottom({required this.child});

  static const double height = 28;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Colors.black, Colors.black, Colors.transparent],
        stops: <double>[0, math.max(0, 1 - height / rect.height), 1],
      ).createShader(rect),
      child: child,
    );
  }
}

class _CreateFolderTile extends StatelessWidget {
  const _CreateFolderTile();

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(PrismRadius.xs),
      ),
      child: Icon(Icons.add_rounded, size: 22, color: cs.onSurface),
    );
  }
}

/// One folder in the picker: a small cover, the name and a check box. Screen readers get one checkable node.
class FolderCheckRow extends StatelessWidget {
  const FolderCheckRow({
    super.key,
    required this.title,
    required this.covers,
    required this.checked,
    required this.onTap,
  });

  final String title;
  final List<String> covers;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        checked: checked,
        child: PrismRow(
          title: title,
          padding: _rowPadding,
          leading: FolderCover(covers: covers, size: 40, radius: PrismRadius.xs),
          onTap: onTap,
          trailing: _CheckBox(checked: checked),
        ),
      ),
    );
  }
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Duration duration = context.motion(PrismDurations.fast);
    return AnimatedContainer(
      duration: duration,
      curve: PrismCurves.enter,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: checked ? cs.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: checked ? cs.primary : cs.onSurface.withValues(alpha: 0.35), width: 1.5),
      ),
      child: AnimatedScale(
        duration: duration,
        curve: PrismCurves.pop,
        scale: checked ? 1 : 0.5,
        child: AnimatedOpacity(
          duration: duration,
          opacity: checked ? 1 : 0,
          child: Icon(Icons.check_rounded, size: 18, color: cs.onPrimary),
        ),
      ),
    );
  }
}

class _FolderNameSheet extends StatefulWidget {
  const _FolderNameSheet({
    required this.title,
    required this.actionLabel,
    required this.initialName,
    required this.hint,
    required this.maxLength,
    required this.normalize,
  });

  final String title;
  final String actionLabel;
  final String initialName;
  final String? hint;
  final int maxLength;
  final String? Function(String raw) normalize;

  @override
  State<_FolderNameSheet> createState() => _FolderNameSheetState();
}

class _FolderNameSheetState extends State<_FolderNameSheet> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialName)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String? name = widget.normalize(_controller.text);
    if (name != null) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      title: widget.title,
      actions: <Widget>[
        PrismButton(
          label: widget.actionLabel,
          expand: true,
          onPressed: widget.normalize(_controller.text) == null ? null : _submit,
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
        child: PrismTextField(
          controller: _controller,
          hint: widget.hint ?? context.l10n.foldersNameHint,
          autofocus: true,
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
      ),
    );
  }
}

/// A folder add teaches the For you feed, like a favourite. Old favourites without a wall model teach nothing.
TasteSignal? _folderAddSignal(FavouriteWallEntity wall) => switch (wall) {
  PrismFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(
    TasteAction.folderAdd,
    wallpaper.core,
    tags: wallpaper.tags,
    collections: wallpaper.collections,
  ),
  WallhavenFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(
    TasteAction.folderAdd,
    wallpaper.core,
    tags: wallpaper.tags,
  ),
  PexelsFavouriteWall(:final wallpaper) => TasteSignal.forWallpaper(TasteAction.folderAdd, wallpaper.core),
  _ => null,
};
