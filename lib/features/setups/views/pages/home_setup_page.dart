import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/state/app_state.dart' as app_state;
import 'package:Prism/core/utils/edge_to_edge_overlay_style.dart';
import 'package:Prism/core/wallpaper/wallpaper_source.dart';
import 'package:Prism/core/widgets/content_report/content_report_sheet.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/admin_review/views/widgets/full_screen_image_view.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/domain/setup_steps.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_heart.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/features/user_blocks/user_block_actions.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the wallpaper of a setup on its own page.
void openSetupWallpaper(BuildContext context, PrismSetupWallpaper wallpaper) {
  PrismHaptics.tap();
  unawaited(
    context.router.push(
      WallpaperDetailRoute(
        wallId: wallpaper.wallId,
        source: WallpaperSource.prism,
        thumbnailUrl: wallpaper.thumbUrl,
        aspectRatio: 9 / 19.5,
      ),
    ),
  );
}

/// Opens the store on a search for [name]. The setup holds a name, never a link.
Future<bool> openStoreFor(BuildContext context, String name) async {
  final AppLocalizations l10n = context.l10n;
  try {
    if (await launchUrl(storeSearchUri(name, SetupPlatform.device), mode: LaunchMode.externalApplication)) return true;
  } catch (error, stackTrace) {
    logger.w('[Setups] store did not open', error: error, stackTrace: stackTrace);
  }
  toasts.error(l10n.setupsStoreError);
  return false;
}

/// One setup: its screens, what is in it, and the way to copy it.
@RoutePage()
class HomeSetupPage extends StatefulWidget {
  const HomeSetupPage({super.key, required this.setupId, this.setup});

  final String setupId;

  /// The setup from the list the user tapped, so the page has something to show at once.
  final HomeSetup? setup;

  @override
  State<HomeSetupPage> createState() => _HomeSetupPageState();
}

class _HomeSetupPageState extends State<HomeSetupPage> {
  final SetupsRepository _repository = getIt<SetupsRepository>();
  late HomeSetup? _setup = widget.setup;
  bool _failed = false;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    unawaited(getIt<SavedSetupsStore>().ensureLoaded().catchError((Object _) {}));
    if (_setup == null) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final HomeSetup? setup = await _repository.byId(widget.setupId);
      if (!mounted) return;
      setState(() {
        _setup = setup;
        _gone = setup == null;
      });
    } catch (error, stackTrace) {
      logger.w('[Setups] setup did not load', error: error, stackTrace: stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final HomeSetup? setup = _setup;
    if (setup != null) return _SetupView(setup: setup, repository: _repository);
    final AppLocalizations l10n = context.l10n;
    return PrismPage(
      title: l10n.setupsTitle,
      body: _gone
          ? GlintState(kind: GlintStateKind.empty, title: l10n.setupsGoneTitle, body: l10n.setupsGoneBody)
          : _failed
          ? GlintState(
              kind: GlintStateKind.error,
              title: l10n.setupsLoadError,
              body: l10n.wallpaperCheckConnection,
              actionLabel: l10n.wallpaperTryAgain,
              onAction: _load,
            )
          : PrismSkeleton.cards(count: 2, height: 360),
    );
  }
}

class _SetupView extends StatefulWidget {
  const _SetupView({required this.setup, required this.repository});

  final HomeSetup setup;
  final SetupsRepository repository;

  @override
  State<_SetupView> createState() => _SetupViewState();
}

class _SetupViewState extends State<_SetupView> {
  final ScrollController _scroll = ScrollController();
  final PageController _pages = PageController();
  bool _showsLock = false;

  /// The text has reached the status bar, so the strip under it turns solid.
  final ValueNotifier<bool> _pastStage = ValueNotifier<bool>(false);

  HomeSetup get setup => widget.setup;
  SetupPlatform get _device => SetupPlatform.device;
  bool get _forThisPhone => setup.platform == _device;

  @override
  void dispose() {
    _scroll.dispose();
    _pages.dispose();
    _pastStage.dispose();
    super.dispose();
  }

  bool _isPastStage(BuildContext context, double pixels) =>
      pixels > _stageHeight(context) - MediaQuery.paddingOf(context).top - _barHeight;

  /// A turned screen moves the threshold without a scroll.
  void _syncPastStageAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _pastStage.value = _isPastStage(context, _scroll.offset);
    });
  }

  void _show({required bool lock}) {
    setState(() => _showsLock = lock);
    final int page = lock ? 1 : 0;
    if (context.reduceMotion) {
      _pages.jumpToPage(page);
    } else {
      unawaited(_pages.animateToPage(page, duration: PrismDurations.base, curve: PrismCurves.move));
    }
  }

  void _openFull(SetupScreen screen) {
    PrismHaptics.tap();
    unawaited(FullScreenImageView.show(context, screen.fullUrl));
  }

  /// Setups for this phone that share a style. The first style counts, because a list filters on one thing.
  Future<List<HomeSetup>> _similar() async {
    final SetupsPage page = await widget.repository.list(
      facet: setup.styles.isEmpty ? null : SetupFacet.style(setup.styles.first),
      platform: _device,
      limit: 13,
    );
    return page.setups.where((HomeSetup other) => other.id != setup.id).take(12).toList(growable: false);
  }

  Future<void> _openMenu() async {
    final AppLocalizations l10n = context.l10n;
    final VoidCallback? action = await showPrismSheet<VoidCallback>(
      context,
      routeName: 'setup_menu_sheet',
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      builder: (BuildContext sheetContext) => PrismSheetBody(
        title: setup.name,
        child: PrismGroup(
          children: <Widget>[
            PrismRow(
              icon: PrismIcons.outlinedFlag,
              title: l10n.setupsReport,
              onTap: () => Navigator.of(sheetContext).pop(_report),
            ),
            PrismRow(
              icon: PrismIcons.block,
              title: l10n.setupsBlock(setup.creatorName),
              destructive: true,
              onTap: () => Navigator.of(sheetContext).pop(_block),
            ),
          ],
        ),
      ),
    );
    if (mounted) action?.call();
  }

  void _report() =>
      unawaited(showContentReportSheet(context, contentType: 'homeSetup', targetFirestoreDocId: setup.id));

  void _block() => unawaited(
    confirmAndBlockUser(
      context: context,
      targetUserId: setup.creatorUid,
      displayName: setup.creatorName,
      source: 'setup',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<SetupStep> steps = setupSteps(setup, _device);
    final bool own = app_state.prismUser.loggedIn && app_state.prismUser.id == setup.creatorUid;
    if (_scroll.hasClients && _pastStage.value != _isPastStage(context, _scroll.offset)) {
      _syncPastStageAfterLayout();
    }
    return Scaffold(
      backgroundColor: cs.surface,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.xs, PrismSpace.page, PrismSpace.md),
        child: PrismMaxWidth(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              SetupHeart(setup: setup, surface: 'setup', filled: true),
              if (steps.isNotEmpty) ...<Widget>[
                const SizedBox(width: PrismSpace.sm),
                Expanded(
                  child: PrismButton(
                    label: _forThisPhone ? l10n.setupsGet : l10n.setupsUseWallpaper,
                    expand: true,
                    onPressed: () => switch (setup.wallpaper) {
                      final PrismSetupWallpaper wallpaper when !_forThisPhone => openSetupWallpaper(context, wallpaper),
                      _ => unawaited(context.router.push(SetupStepsRoute(setupId: setup.id, setup: setup))),
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      body: Stack(
        children: <Widget>[
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (ScrollUpdateNotification scroll) {
              if (scroll.metrics.axis == Axis.vertical) {
                _pastStage.value = _isPastStage(context, scroll.metrics.pixels);
              }
              return false;
            },
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: PrismSpace.xl),
              children: <Widget>[
                _stage(context),
                PrismMaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(PrismSpace.page, PrismSpace.lg, PrismSpace.page, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Semantics(header: true, child: Text(setup.name, style: PrismTextStyles.screenTitle(context))),
                        if (setup.note.isNotEmpty) ...<Widget>[
                          const SizedBox(height: PrismSpace.xs),
                          Text(setup.note, style: PrismTextStyles.body(context)),
                        ],
                        const SizedBox(height: PrismSpace.md),
                        _creator(context),
                        if (!_forThisPhone) ...<Widget>[
                          const SizedBox(height: PrismSpace.md),
                          _otherPhone(context, steps),
                        ],
                        PrismSectionHeader(title: l10n.setupsParts),
                        _parts(context),
                      ],
                    ),
                  ),
                ),
                SetupsRailSection(
                  title: _forThisPhone ? l10n.wallpaperMoreLikeThis : l10n.setupsSimilarForPhone(_device.label(l10n)),
                  load: _similar,
                  surface: 'similar',
                ),
              ],
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, child: _bar(context, own: own)),
        ],
      ),
    );
  }

  static const double _barHeight = 60;

  double _stageHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + (MediaQuery.sizeOf(context).height * 0.58).clamp(360.0, 640.0) + 120;

  /// Back and More stay on screen while the page scrolls under them.
  Widget _bar(BuildContext context, {required bool own}) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: _pastStage,
      builder: (BuildContext context, bool solid, _) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: edgeToEdgeOverlayStyle(
          statusBarIconBrightness: solid && theme.brightness == Brightness.light ? Brightness.dark : Brightness.light,
          systemNavigationBarIconBrightness: theme.brightness == Brightness.light ? Brightness.dark : Brightness.light,
        ),
        child: SizedBox(
          height: MediaQuery.paddingOf(context).top + _barHeight,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Transparent over the stage lets taps and drags reach the screenshot; solid absorbs taps over hidden rows.
              IgnorePointer(
                ignoring: !solid,
                child: AnimatedContainer(
                  duration: context.motion(PrismDurations.fast),
                  // The dark top keeps the clock readable while a light screenshot scrolls under it.
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: solid
                          ? <Color>[theme.colorScheme.surface, theme.colorScheme.surface]
                          : <Color>[
                              PrismColors.imageScrim.withValues(alpha: 0.5),
                              PrismColors.imageScrim.withValues(alpha: 0),
                            ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(PrismSpace.page, MediaQuery.paddingOf(context).top, PrismSpace.page, 0),
                child: Row(
                  children: <Widget>[
                    PrismIconButton(
                      icon: PrismIcons.arrowBack,
                      tooltip: l10n.coreBack,
                      onImage: !solid,
                      onPressed: () => context.router.maybePop(),
                    ),
                    const Spacer(),
                    if (!own)
                      PrismIconButton(
                        icon: PrismIcons.moreHoriz,
                        tooltip: l10n.navMore,
                        onImage: !solid,
                        onPressed: _openMenu,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final double top = MediaQuery.paddingOf(context).top;
    final SetupScreen? lock = setup.lock;
    final SetupWallpaper wall = setup.wallpaper;
    final String backdrop = wall is PrismSetupWallpaper && wall.thumbUrl.isNotEmpty
        ? wall.thumbUrl
        : setup.home.thumbUrl;
    Widget phone(SetupScreen shot, String label) => Center(
      child: AspectRatio(
        aspectRatio: shot.aspectRatio,
        child: Semantics(
          button: true,
          label: l10n.setupsOpenFull(label),
          child: GestureDetector(
            onTap: () => _openFull(shot),
            child: SetupPicture(url: shot.fullUrl, radius: PrismRadius.lg),
          ),
        ),
      ),
    );
    return SizedBox(
      height: _stageHeight(context),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // The wallpaper, too soft to compete with the phone in front of it.
          RepaintBoundary(
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30, tileMode: TileMode.clamp),
                child: PrismImageTile(url: backdrop, borderRadius: BorderRadius.zero),
              ),
            ),
          ),
          ColoredBox(color: PrismColors.imageScrim.withValues(alpha: 0.35)),
          Padding(
            padding: EdgeInsets.fromLTRB(PrismSpace.page, top + _barHeight, PrismSpace.page, PrismSpace.sm),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (int page) => setState(() => _showsLock = page == 1),
                    children: <Widget>[
                      phone(setup.home, l10n.setupsHomeScreen),
                      if (lock != null) phone(lock, l10n.setupsLockScreen),
                    ],
                  ),
                ),
                if (lock != null) ...<Widget>[
                  const SizedBox(height: PrismSpace.xs),
                  _ScreenSwitch(
                    showsLock: _showsLock,
                    onChanged: (bool lock) => _show(lock: lock),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _creator(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Material(
      type: MaterialType.transparency,
      child: PrismRow(
        padding: EdgeInsets.zero,
        leading: PrismAvatar(url: setup.creatorPhoto, name: setup.creatorName),
        title: setup.creatorName.isEmpty ? l10n.accountCreatorFallback : setup.creatorName,
        subtitle: setup.saveCount > 0
            ? '${l10n.setupsMadeOn(setup.platform.label(l10n))} · ${l10n.setupsSaves(setup.saveCount)}'
            : l10n.setupsMadeOn(setup.platform.label(l10n)),
        onTap: () {
          PrismHaptics.tap();
          unawaited(context.router.push(ProfileRoute(profileIdentifier: setup.creatorUid)));
        },
      ),
    );
  }

  Widget _otherPhone(BuildContext context, List<SetupStep> steps) {
    final AppLocalizations l10n = context.l10n;
    final String theirs = setup.platform.label(l10n);
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(PrismIcons.info, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: PrismSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.setupsMadeFor(theirs), style: PrismTextStyles.rowTitle(context)),
                Text(
                  steps.isEmpty ? l10n.setupsOtherPhoneNothing(theirs) : l10n.setupsOtherPhoneWallpaper(theirs),
                  style: PrismTextStyles.caption(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _parts(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupWallpaper wallpaper = setup.wallpaper;
    final SetupPart? icons = setup.icons;
    final String store = _device == SetupPlatform.ios ? l10n.setupsAppStore : l10n.setupsGooglePlay;
    final Color hint = Theme.of(context).colorScheme.onSurface.withValues(alpha: PrismInk.iconAlpha);
    // A part from the other phone's store has nowhere to go on this one.
    PrismRow part(IconData icon, String title, String kind, SetupPart part) {
      final bool opens = _forThisPhone && !part.builtIn;
      return PrismRow(
        icon: icon,
        title: title,
        subtitle: part.builtIn ? l10n.setupsBuiltIn(kind) : (opens ? l10n.setupsInStore(kind, store) : kind),
        trailing: opens ? Icon(PrismIcons.openInNew, size: 20, color: hint) : null,
        onTap: opens ? () => openStoreFor(context, part.name) : null,
      );
    }

    return PrismGroup(
      children: <Widget>[
        switch (wallpaper) {
          PrismSetupWallpaper() => PrismRow(
            leading: _WallThumb(url: wallpaper.thumbUrl),
            title: setupWallpaperLabel(wallpaper, l10n),
            subtitle: wallpaper.by.isEmpty ? l10n.setupsWallOnPrism : l10n.setupsWallBy(wallpaper.by),
            onTap: () => openSetupWallpaper(context, wallpaper),
          ),
          OtherSetupWallpaper() => PrismRow(
            icon: PrismIcons.wallpaper,
            title: setupWallpaperLabel(wallpaper, l10n),
            subtitle: l10n.setupsWallNotOnPrism,
          ),
        },
        if (setup.launcher.isNotEmpty)
          part(
            PrismIcons.home,
            setup.launcher,
            l10n.setupsLauncher,
            SetupPart(setup.launcher, builtIn: builtInLaunchers.contains(setup.launcher)),
          ),
        if (icons != null) part(PrismIcons.apps, iconLookLabel(icons, l10n), l10n.setupsIcons, icons),
        for (final SetupPart widget in setup.widgets) part(PrismIcons.widgets, widget.name, l10n.setupsWidget, widget),
      ],
    );
  }
}

class _WallThumb extends StatelessWidget {
  const _WallThumb({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: PrismSize.iconTile,
    child: SetupPicture(url: url, radius: PrismRadius.xs),
  );
}

/// Home or Lock, on the picture: white on a dark pill in every theme.
class _ScreenSwitch extends StatelessWidget {
  const _ScreenSwitch({required this.showsLock, required this.onChanged});

  final bool showsLock;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final double tap = prismTapTarget(context);
    Widget option(String label, bool lock) {
      final bool on = showsLock == lock;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            PrismHaptics.selection();
            onChanged(lock);
          },
          child: AnimatedContainer(
            duration: context.motion(PrismDurations.fast),
            constraints: BoxConstraints(minHeight: tap),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: PrismSpace.lg),
            decoration: BoxDecoration(
              color: PrismColors.onPrimary.withValues(alpha: on ? 1 : 0),
              borderRadius: BorderRadius.circular(PrismRadius.pill),
            ),
            child: Text(
              label,
              style: PrismTextStyles.button.copyWith(
                fontSize: 14,
                color: on ? PrismColors.imageScrim : PrismColors.onPrimary,
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: PrismColors.imageScrim.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(PrismRadius.pill),
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: IntrinsicWidth(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Expanded(child: option(l10n.setupsHome, false)),
              Expanded(child: option(l10n.setupsLock, true)),
            ],
          ),
        ),
      ),
    );
  }
}
