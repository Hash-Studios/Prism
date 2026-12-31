import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/views/home_fit_sheet.dart' show HomeShotPicker, pickHomeShot;
import 'package:Prism/features/setups/data/setup_shot.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_part_sheet.dart';
import 'package:Prism/features/setups/views/widgets/setup_shot_view.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/features/wallpaper_history/data/history_wall_stores.dart';
import 'package:Prism/features/wallpaper_history/domain/entities/history_wall.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Shares a home screen in three steps: the screenshots, what is in them, and a name. Nothing leaves the phone before
/// "Send for review". With [fix] it opens the user's own rejected setup, filled in.
@RoutePage()
class ShareSetupPage extends StatefulWidget {
  const ShareSetupPage({super.key, this.fix, this.pickShot});

  final HomeSetup? fix;

  /// Test seam. Null uses the photo picker.
  final HomeShotPicker? pickShot;

  @override
  State<ShareSetupPage> createState() => _ShareSetupPageState();
}

class _ShareSetupPageState extends State<ShareSetupPage> {
  static const int _steps = 3;

  late final SetupPlatform _platform = widget.fix?.platform ?? SetupPlatform.device;
  late final TextEditingController _name = TextEditingController(text: widget.fix?.name);
  late final TextEditingController _note = TextEditingController(text: widget.fix?.note);
  late final Set<SetupStyle> _styles = <SetupStyle>{...?widget.fix?.styles};
  late final List<SetupPart> _widgets = <SetupPart>[...?widget.fix?.widgets];
  late String _launcher = widget.fix?.launcher ?? '';
  late SetupPart? _icons = widget.fix?.icons;
  late final SetupWallpaper _initialWallpaper = widget.fix?.wallpaper ?? _lastWallpaper();
  late SetupWallpaper _wallpaper = _initialWallpaper;

  /// Null until the user picks one, or while the stored one of a fix loads.
  SetupShot? _home;
  SetupShot? _lock;

  /// The user picked another screenshot or hid something, so it goes up again.
  bool _homeChanged = false;
  bool _lockChanged = false;

  int _step = 0;

  /// The screenshot that is being opened: true for the Home Screen.
  bool? _opening;
  bool _sending = false;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    _track(widget.fix == null ? 'opened' : 'fix_opened');
    if (widget.fix case final HomeSetup fix) unawaited(_openStored(fix));
  }

  @override
  void dispose() {
    if (!_sent) _track('left');
    _home?.dispose();
    _lock?.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _track(String action, {String? reason}) =>
      unawaited(analytics.track(SetupShareActionEvent(action: action, step: _step + 1, reason: reason)));

  /// The Prism wallpapers this phone set or saved, newest first.
  static List<HistoryWall> _recentWalls() {
    if (!getIt.isRegistered<SyncedHistoryStore>()) return const <HistoryWall>[];
    final Set<String> seen = <String>{};
    return <HistoryWall>[
      ...getIt<SyncedHistoryStore>().items().where(
        (HistoryWall wall) => wall.source == WallpaperSource.prism && seen.add(wall.id),
      ),
    ];
  }

  static PrismSetupWallpaper _fromHistory(HistoryWall wall) =>
      PrismSetupWallpaper(wallId: wall.id, title: '', thumbUrl: wall.thumbnailUrl);

  /// A guess, and the row says so. Prism cannot recognise a wallpaper in a screenshot yet.
  static SetupWallpaper _lastWallpaper() {
    final HistoryWall? last = _recentWalls().firstOrNull;
    return last == null ? const OtherSetupWallpaper() : _fromHistory(last);
  }

  bool get _dirty =>
      _homeChanged ||
      _lockChanged ||
      _name.text.trim() != (widget.fix?.name ?? '') ||
      _note.text.trim() != (widget.fix?.note ?? '') ||
      !setEquals(_styles, <SetupStyle>{...?widget.fix?.styles}) ||
      _launcher != (widget.fix?.launcher ?? '') ||
      _icons != widget.fix?.icons ||
      !listEquals(_widgets, widget.fix?.widgets ?? const <SetupPart>[]) ||
      _wallpaper != _initialWallpaper;

  bool get _hasHome => _home != null || (widget.fix != null && !_homeChanged);

  /// The stored screenshots of a setup that needs a change, so the user can hide a part without a new screenshot.
  Future<void> _openStored(HomeSetup fix) async {
    Future<SetupShot?> open(SetupScreen? screen, {required bool isHome}) async {
      if (screen == null) return null;
      final file = await PrismImageCache.instance.getSingleFile(screen.fullUrl);
      return SetupShot.decode(await file.readAsBytes(), platform: fix.platform, isHome: isHome);
    }

    try {
      final SetupShot? home = await open(fix.home, isHome: true);
      if (!mounted || _homeChanged) {
        home?.dispose();
      } else {
        setState(() => _home = home);
      }
      final SetupShot? lock = await open(fix.lock, isHome: false);
      if (!mounted || _lockChanged) {
        lock?.dispose();
      } else {
        setState(() => _lock = lock);
      }
    } catch (error) {
      // The tile then shows the stored picture, and a tap picks a new one.
      logger.w('[Setups] stored screenshot did not open: ${error.runtimeType}');
    }
  }

  Future<void> _pick({required bool isHome}) async {
    if (_opening != null) return;
    final AppLocalizations l10n = context.l10n;
    setState(() => _opening = isHome);
    SetupShot? shot;
    try {
      final Uint8List? bytes = await (widget.pickShot ?? pickHomeShot)();
      if (bytes == null || !mounted) return;
      shot = await SetupShot.decode(bytes, platform: _platform, isHome: isHome);
      if (!mounted) return;
      setState(() {
        if (isHome) {
          _home?.dispose();
          _home = shot;
          _homeChanged = true;
        } else {
          _lock?.dispose();
          _lock = shot;
          _lockChanged = true;
        }
      });
      shot = null;
      _track(isHome ? 'home_added' : 'lock_added');
    } on SetupShotProblem catch (problem) {
      _track('pick_refused', reason: problem.tooSmall ? 'too_small' : 'not_phone');
      toasts.error(problem.tooSmall ? l10n.setupsErrorTooSmall : l10n.setupsErrorNotPhone);
    } catch (error) {
      // The type only. A screenshot and its bytes never reach a log.
      logger.w('[Setups] screenshot unreadable: ${error.runtimeType}');
      _track('pick_refused', reason: 'unreadable');
      toasts.error(l10n.setupsErrorUnreadable);
    } finally {
      shot?.dispose();
      if (mounted && _opening != null) setState(() => _opening = null);
    }
  }

  void _toggle(SetupShot shot, Offset point, {required bool isHome}) {
    if (!shot.toggleAt(point)) return;
    PrismHaptics.selection();
    setState(() => isHome ? _homeChanged = true : _lockChanged = true);
  }

  void _removeLock() {
    setState(() {
      _lock?.dispose();
      _lock = null;
      _lockChanged = true;
    });
  }

  Future<void> _back() async {
    if (_sending) return;
    if (_step > 0) {
      setState(() => _step--);
      return;
    }
    final AppLocalizations l10n = context.l10n;
    if (_dirty) {
      final bool leave = await showPrismConfirm(
        context,
        title: l10n.setupsLeaveTitle,
        message: l10n.setupsLeaveBody,
        confirmLabel: l10n.setupsLeave,
        destructive: true,
      );
      if (!leave || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  void _next() {
    FocusScope.of(context).unfocus();
    setState(() => _step++);
    _track('step');
  }

  Future<void> _send() async {
    if (_sending || _sent) return;
    FocusScope.of(context).unfocus();
    final AppLocalizations l10n = context.l10n;
    setState(() => _sending = true);
    try {
      await getIt<SetupsRepository>().submit(
        SetupSubmission(
          setupId: widget.fix?.id,
          platform: _platform,
          name: _name.text,
          note: _note.text,
          styles: _styles.toList(growable: false),
          wallpaper: _wallpaper,
          launcher: _launcher,
          icons: _icons,
          widgets: _widgets,
          home: _homeChanged ? await _home?.encode() : null,
          lock: _lockChanged ? await _lock?.encode() : null,
          removeLock: _lockChanged && _lock == null && widget.fix != null,
        ),
      );
      if (!mounted) return;
      _sent = true;
      _track('sent');
      PrismHaptics.success();
      await _showSent();
    } catch (error) {
      final SetupSubmitFailure failure = error is SetupSubmitException ? error.failure : SetupSubmitFailure.failed;
      logger.w('[Setups] submit failed: ${failure.name}');
      _track('send_failed', reason: failure.name);
      PrismHaptics.error();
      toasts.error(switch (failure) {
        SetupSubmitFailure.notPhoneShot => l10n.setupsErrorNotPhone,
        SetupSubmitFailure.tooSmall => l10n.setupsErrorTooSmall,
        SetupSubmitFailure.unreadable => l10n.setupsErrorUnreadable,
        SetupSubmitFailure.textRejected => l10n.setupsErrorText,
        SetupSubmitFailure.tooManyWaiting => l10n.setupsErrorTooMany,
        SetupSubmitFailure.dailyLimit => l10n.setupsErrorDaily,
        SetupSubmitFailure.wallGone => l10n.setupsErrorWallGone,
        SetupSubmitFailure.failed => l10n.setupsErrorSend,
      }, haptic: false);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _showSent() async {
    final StackRouter router = context.router;
    final AppLocalizations l10n = context.l10n;
    final bool? uploads = await showPrismSheet<bool>(
      context,
      routeName: 'setup_sent_sheet',
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      builder: (BuildContext sheetContext) => PrismSheetBody(
        mood: GlintMood.happy,
        centered: true,
        title: l10n.setupsSentTitle(_name.text.trim()),
        message: l10n.setupsSentBody,
        actions: <Widget>[
          PrismButton(
            label: l10n.setupsSeeUploads,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          PrismButton(
            label: l10n.actionDone,
            expand: true,
            variant: PrismButtonVariant.ghost,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    );
    if (!mounted) return;
    // A fix came from Your uploads, which is under this page already.
    if (uploads == true && widget.fix == null) {
      unawaited(router.replace(ReviewRoute(showSetups: true)));
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _editWallpaper() async {
    final AppLocalizations l10n = context.l10n;
    final List<HistoryWall> walls = _recentWalls();
    final SetupWallpaper current = _wallpaper;
    final SetupWallpaper? picked = await showPrismSheet<SetupWallpaper>(
      context,
      routeName: 'setup_wallpaper_sheet',
      builder: (BuildContext sheetContext) => PrismSheetBody(
        title: l10n.setupsWallpaper,
        message: walls.isEmpty ? l10n.setupsWallNoHistory : l10n.setupsWallPick,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (walls.isNotEmpty) ...<Widget>[
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: PrismSpace.xs,
                crossAxisSpacing: PrismSpace.xs,
                childAspectRatio: setupTileAspect,
                children: <Widget>[
                  for (final (int i, HistoryWall wall) in walls.take(12).indexed)
                    Semantics(
                      button: true,
                      selected: _fromHistory(wall) == current,
                      label: l10n.setupsWallNumber(i + 1),
                      child: GestureDetector(
                        onTap: () => Navigator.of(sheetContext).pop(_fromHistory(wall)),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            SetupPicture(url: wall.thumbnailUrl, radius: PrismRadius.xs),
                            if (_fromHistory(wall) == current)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(PrismRadius.xs),
                                  border: Border.all(color: Theme.of(sheetContext).colorScheme.primary, width: 3),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: PrismSpace.md),
            ],
            PrismGroup(
              children: <Widget>[
                PrismRow(
                  icon: PrismIcons.photoLibrary,
                  title: l10n.setupsWallOther,
                  subtitle: l10n.setupsWallNotOnPrism,
                  trailing: current is OtherSetupWallpaper
                      ? Icon(PrismIcons.check, color: Theme.of(sheetContext).colorScheme.primary)
                      : const SizedBox.shrink(),
                  onTap: () => Navigator.of(sheetContext).pop(const OtherSetupWallpaper()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _wallpaper = picked);
  }

  Future<void> _editLauncher() async {
    final AppLocalizations l10n = context.l10n;
    final SetupPart? picked = await showSetupPartSheet(
      context,
      title: l10n.setupsLauncher,
      hint: l10n.setupsLauncherHint,
      suggestions: <SetupPart>[
        for (final String name in androidLaunchers) SetupPart(name, builtIn: builtInLaunchers.contains(name)),
      ],
      labelOf: (SetupPart part) => part.name,
      selected: SetupPart(_launcher, builtIn: builtInLaunchers.contains(_launcher)),
    );
    if (picked != null && mounted) setState(() => _launcher = picked.name);
  }

  Future<void> _editIcons() async {
    final AppLocalizations l10n = context.l10n;
    final bool iphone = _platform == SetupPlatform.ios;
    final SetupPart? picked = await showSetupPartSheet(
      context,
      title: l10n.setupsIcons,
      hint: iphone ? l10n.setupsIconsHintIphone : l10n.setupsIconsHintAndroid,
      suggestions: iphone
          ? iosIconLooks
          : <SetupPart>[...androidIconLooks, for (final String name in androidIconPacks) SetupPart(name)],
      labelOf: (SetupPart part) => iconLookLabel(part, l10n),
      selected: _icons,
    );
    if (picked != null && mounted) setState(() => _icons = picked);
  }

  /// [index] null adds a widget.
  Future<void> _editWidget(int? index) async {
    final AppLocalizations l10n = context.l10n;
    final SetupPart? picked = await showSetupPartSheet(
      context,
      title: l10n.setupsWidget,
      hint: l10n.setupsWidgetHint,
      suggestions: widgetSuggestions(_platform),
      labelOf: (SetupPart part) => part.name,
      selected: index == null ? null : _widgets[index],
    );
    if (picked == null || !mounted) return;
    setState(() => index == null ? _widgets.add(picked) : _widgets[index] = picked);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool ready = setupWords(_name.text).isNotEmpty && _styles.isNotEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: PrismPage(
        title: widget.fix == null ? l10n.setupsShareTitle : l10n.setupsFixTitle,
        onBack: _back,
        headerBottom: _StepBars(step: _step, steps: _steps),
        bottomBar: _step == _steps - 1
            ? PrismButton(
                label: l10n.setupsSend,
                expand: true,
                loading: _sending,
                haptic: false,
                onPressed: ready && !_sent ? _send : null,
              )
            : PrismButton(label: l10n.setupsNext, expand: true, onPressed: _hasHome && _opening == null ? _next : null),
        body: ListView(
          key: ValueKey<int>(_step),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.lg, PrismSpace.page, PrismSpace.xl),
          children: switch (_step) {
            0 => _screens(context),
            1 => _parts(context),
            _ => _naming(context),
          },
        ),
      ),
    );
  }

  List<Widget> _intro(BuildContext context, String title, String body) => <Widget>[
    Semantics(header: true, child: Text(title, style: PrismTextStyles.sectionTitle(context))),
    const SizedBox(height: PrismSpace.xxs),
    Text(body, style: PrismTextStyles.body(context)),
    const SizedBox(height: PrismSpace.lg),
  ];

  List<Widget> _screens(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return <Widget>[
      ..._intro(
        context,
        l10n.setupsScreensTitle,
        _home != null
            ? l10n.setupsScreensHide
            : _platform == SetupPlatform.ios
            ? l10n.setupsScreensIphone
            : l10n.setupsScreensAndroid,
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: _slot(context, isHome: true)),
          const SizedBox(width: PrismSpace.sm),
          Expanded(child: _slot(context, isHome: false)),
        ],
      ),
      // In a fix the screenshots were already sent.
      if (widget.fix == null) ...<Widget>[
        const SizedBox(height: PrismSpace.lg),
        Text(l10n.setupsScreensPrivacy, style: PrismTextStyles.caption(context)),
      ],
    ];
  }

  Widget _slot(BuildContext context, {required bool isHome}) {
    final AppLocalizations l10n = context.l10n;
    final String label = isHome ? l10n.setupsHomeScreen : l10n.setupsLockScreen;
    final SetupShot? shot = isHome ? _home : _lock;
    final bool opening = _opening == isHome;
    final SetupScreen? stored = isHome
        ? (_homeChanged ? null : widget.fix?.home)
        : (_lockChanged ? null : widget.fix?.lock);
    if (shot == null && stored == null) {
      return AspectRatio(
        aspectRatio: setupTileAspect,
        child: PrismCard(
          radius: PrismRadius.tile,
          padding: const EdgeInsets.all(PrismSpace.sm),
          semanticLabel: isHome ? l10n.setupsAddHome : l10n.setupsAddLock,
          onTap: opening ? null : () => unawaited(_pick(isHome: isHome)),
          child: ExcludeSemantics(
            child: Center(
              child: opening
                  ? const PrismSpinner()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(PrismIcons.addPhotoAlternate, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(height: PrismSpace.xs),
                        Text(label, textAlign: TextAlign.center, style: PrismTextStyles.rowTitle(context)),
                        Text(
                          isHome ? l10n.setupsChooseScreenshot : l10n.setupsOptional,
                          textAlign: TextAlign.center,
                          style: PrismTextStyles.caption(context),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (shot != null)
          // Both screens have squares with the same names, so a screen reader goes through one screen at a time.
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: label,
            child: SetupShotView(
              shot: shot,
              onToggle: (Offset point) => _toggle(shot, point, isHome: isHome),
            ),
          )
        else
          AspectRatio(
            aspectRatio: stored!.aspectRatio,
            child: SetupPicture(url: stored.fullUrl),
          ),
        const SizedBox(height: PrismSpace.xxs),
        Row(
          children: <Widget>[
            Expanded(child: Text(label, style: PrismTextStyles.rowTitle(context))),
            if (!isHome)
              PrismIconButton(
                icon: PrismIcons.delete,
                tooltip: l10n.setupsRemoveLock,
                filled: false,
                onPressed: _removeLock,
              ),
            PrismIconButton(
              icon: PrismIcons.photoLibrary,
              tooltip: isHome ? l10n.setupsReplaceHome : l10n.setupsReplaceLock,
              filled: false,
              onPressed: opening ? null : () => unawaited(_pick(isHome: isHome)),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _parts(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupWallpaper wallpaper = _wallpaper;
    final int found = _home?.widgetCount ?? 0;
    final SetupPart? icons = _icons;
    return <Widget>[
      ..._intro(context, l10n.setupsPartsTitle, l10n.setupsPartsBody),
      PrismGroup(
        children: <Widget>[
          PrismRow(
            leading: wallpaper is PrismSetupWallpaper
                ? SizedBox.square(
                    dimension: PrismSize.iconTile,
                    child: SetupPicture(url: wallpaper.thumbUrl, radius: PrismRadius.xs),
                  )
                : null,
            icon: PrismIcons.wallpaper,
            title: setupWallpaperLabel(wallpaper, l10n),
            subtitle: wallpaper is PrismSetupWallpaper
                ? (widget.fix == null ? l10n.setupsWallGuess : l10n.setupsWallpaper)
                : l10n.setupsWallNotOnPrism,
            onTap: _editWallpaper,
          ),
          if (_platform == SetupPlatform.android)
            PrismRow(
              icon: PrismIcons.home,
              title: _launcher.isEmpty ? l10n.setupsAddLauncher : _launcher,
              subtitle: _launcher.isEmpty ? l10n.setupsOptional : l10n.setupsLauncher,
              onTap: _editLauncher,
            ),
          PrismRow(
            icon: PrismIcons.apps,
            title: icons == null ? l10n.setupsAddIcons : iconLookLabel(icons, l10n),
            subtitle: icons == null ? l10n.setupsOptional : l10n.setupsIcons,
            onTap: _editIcons,
          ),
        ],
      ),
      PrismSectionHeader(title: l10n.setupsWidgets),
      if (found > _widgets.length) ...<Widget>[
        Text(l10n.setupsWidgetsFound(found), style: PrismTextStyles.body(context)),
        const SizedBox(height: PrismSpace.sm),
      ],
      PrismGroup(
        children: <Widget>[
          for (final (int i, SetupPart part) in _widgets.indexed)
            PrismRow(
              icon: PrismIcons.widgets,
              title: part.name,
              subtitle: part.builtIn ? l10n.setupsOnPhone : l10n.setupsFromStore,
              onTap: () => _editWidget(i),
              trailing: PrismIconButton(
                icon: PrismIcons.close,
                tooltip: l10n.setupsRemovePart(part.name),
                filled: false,
                onPressed: () => setState(() => _widgets.removeAt(i)),
              ),
            ),
          if (_widgets.length < setupMaxWidgets)
            PrismRow(icon: PrismIcons.add, title: l10n.setupsAddWidget, onTap: () => _editWidget(null)),
        ],
      ),
    ];
  }

  List<Widget> _naming(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupShot? home = _home;
    return <Widget>[
      Row(
        children: <Widget>[
          SizedBox(
            width: 84,
            child: home != null
                ? SetupShotView(shot: home, radius: PrismRadius.sm)
                : AspectRatio(
                    aspectRatio: setupTileAspect,
                    child: SetupPicture(url: widget.fix?.home.thumbUrl ?? '', radius: PrismRadius.sm),
                  ),
          ),
          const SizedBox(width: PrismSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(l10n.setupsNameTitle, style: PrismTextStyles.sectionTitle(context)),
                ),
                const SizedBox(height: PrismSpace.xxs),
                Text(l10n.setupsNameBody, style: PrismTextStyles.body(context)),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: PrismSpace.xl),
      PrismTextField(
        controller: _name,
        label: l10n.setupsName,
        hint: l10n.setupsNameHint,
        maxLength: setupMaxName,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: PrismSpace.md),
      PrismTextField(
        controller: _note,
        label: l10n.setupsNote,
        hint: l10n.setupsNoteHint,
        minLines: 2,
        maxLines: 4,
        maxLength: setupMaxNote,
        textCapitalization: TextCapitalization.sentences,
      ),
      const SizedBox(height: PrismSpace.md),
      Text(l10n.setupsStylePick, style: PrismTextStyles.rowTitle(context)),
      const SizedBox(height: PrismSpace.xs),
      Wrap(
        spacing: PrismSpace.xs,
        children: <Widget>[
          for (final SetupStyle style in SetupStyle.values)
            PrismChip(
              label: style.label(l10n),
              selected: _styles.contains(style),
              onTap: () => setState(() {
                if (_styles.remove(style)) return;
                // The oldest choice makes room, so a tap never does nothing.
                if (_styles.length == setupMaxStyles) _styles.remove(_styles.first);
                _styles.add(style);
              }),
            ),
        ],
      ),
      const SizedBox(height: PrismSpace.lg),
      Text(l10n.setupsReviewNote, style: PrismTextStyles.caption(context)),
    ];
  }
}

/// Three bars that fill as the user goes on.
class _StepBars extends StatelessWidget {
  const _StepBars({required this.step, required this.steps});

  final int step;
  final int steps;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Semantics(
      label: context.l10n.setupsStepOf(step + 1, steps),
      child: Padding(
        padding: PrismSpace.pageInsets,
        child: Row(
          spacing: PrismSpace.xxs,
          children: <Widget>[
            for (int i = 0; i < steps; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: context.motion(PrismDurations.fast),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= step ? cs.primary : cs.onSurface.withValues(alpha: PrismLook.controlAlpha),
                    borderRadius: BorderRadius.circular(PrismRadius.pill),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
