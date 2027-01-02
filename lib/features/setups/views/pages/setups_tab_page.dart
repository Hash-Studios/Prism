import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/core/widgets/prism_refresh.dart';
import 'package:Prism/features/layout_prefs/domain/entities/layout_prefs.dart';
import 'package:Prism/features/setups/biz/setups_list_cubit.dart';
import 'package:Prism/features/setups/data/saved_setups_store.dart';
import 'package:Prism/features/setups/data/setup_progress_store.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The Setups tab: everyone's home screens. It opens on the user's own kind of phone.
@RoutePage()
class SetupsTabPage extends StatelessWidget {
  const SetupsTabPage({super.key});

  @override
  Widget build(BuildContext context) {
    // A hidden tab stays alive, so without this its loading and empty states draw a frame 60 times a second.
    final TabsRouter? tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(
      enabled: tabs == null || tabs.activeIndex == NavTab.setups.index,
      child: BlocProvider<SetupsListCubit>(
        create: (_) => SetupsListCubit(getIt<SetupsRepository>(), platform: SetupPlatform.device)..load(),
        child: const SetupsBrowseView(),
      ),
    );
  }
}

class SetupsBrowseView extends StatefulWidget {
  const SetupsBrowseView({super.key});

  @override
  State<SetupsBrowseView> createState() => _SetupsBrowseViewState();
}

class _SetupsBrowseViewState extends State<SetupsBrowseView> {
  SetupStyle? _style;

  @override
  void initState() {
    super.initState();
    unawaited(getIt<SavedSetupsStore>().ensureLoaded().catchError((Object _) {}));
  }

  void _track(String kind, String value) => unawaited(analytics.track(SetupsFilteredEvent(kind: kind, value: value)));

  void _setStyle(SetupStyle? style) {
    setState(() => _style = style);
    if (style != null) _track('style', style.name);
    unawaited(context.read<SetupsListCubit>().setFacet(style == null ? null : SetupFacet.style(style)));
  }

  /// One choice from a short list, in a sheet.
  Future<void> _choose<T>({
    required String title,
    required String routeName,
    required List<(T, String, IconData)> options,
    required T selected,
    required ValueChanged<T> onChosen,
  }) async {
    final (T,)? picked = await showPrismSheet<(T,)>(
      context,
      routeName: routeName,
      useRootNavigator: true,
      detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
      builder: (BuildContext sheetContext) => PrismSheetBody(
        title: title,
        child: PrismGroup(
          children: <Widget>[
            for (final (T value, String label, IconData icon) in options)
              Semantics(
                selected: value == selected,
                inMutuallyExclusiveGroup: true,
                child: PrismRow(
                  icon: icon,
                  title: label,
                  trailing: value == selected
                      ? Icon(PrismIcons.check, color: Theme.of(sheetContext).colorScheme.primary)
                      : const SizedBox.shrink(),
                  onTap: () => Navigator.of(sheetContext).pop((value,)),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked.$1 != selected && mounted) {
      PrismHaptics.selection();
      onChosen(picked.$1);
    }
  }

  Future<void> _choosePlatform(SetupPlatform? selected) {
    final AppLocalizations l10n = context.l10n;
    return _choose<SetupPlatform?>(
      title: l10n.setupsPhoneTitle,
      routeName: 'setups_phone_sheet',
      selected: selected,
      options: <(SetupPlatform?, String, IconData)>[
        for (final SetupPlatform platform in <SetupPlatform>[SetupPlatform.device, SetupPlatform.device.other])
          (platform, platform.label(l10n), PrismIcons.smartphone),
        (null, l10n.setupsPlatformAll, PrismIcons.apps),
      ],
      onChosen: _setPlatform,
    );
  }

  void _setPlatform(SetupPlatform? platform) {
    _track('platform', platform?.name ?? 'all');
    unawaited(context.read<SetupsListCubit>().setPlatform(platform));
  }

  Future<void> _chooseSort(SetupSort selected) {
    final AppLocalizations l10n = context.l10n;
    return _choose<SetupSort>(
      title: l10n.setupsSort,
      routeName: 'setups_sort_sheet',
      selected: selected,
      options: <(SetupSort, String, IconData)>[
        (SetupSort.newest, l10n.setupsSortNewest, PrismIcons.schedule),
        (SetupSort.mostSaved, l10n.setupsSortSaved, PrismIcons.favorite),
      ],
      onChosen: (SetupSort sort) {
        _track('sort', sort.name);
        unawaited(context.read<SetupsListCubit>().setSort(sort));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return BlocBuilder<SetupsListCubit, SetupsListState>(
      builder: (BuildContext context, SetupsListState state) => PrismPage(
        title: l10n.setupsTitle,
        showBack: false,
        maxContentWidth: double.infinity,
        actions: <Widget>[
          PrismIconButton(
            icon: PrismIcons.explore,
            tooltip: l10n.setupsExplore,
            onPressed: () {
              PrismHaptics.tap();
              unawaited(context.router.root.push(SetupsExploreRoute(platform: state.platform)));
            },
          ),
          PrismIconButton(icon: PrismIcons.sort, tooltip: l10n.setupsSort, onPressed: () => _chooseSort(state.sort)),
        ],
        headerBottom: _FilterRow(
          platform: state.platform,
          style: _style,
          onPlatform: () => _choosePlatform(state.platform),
          onStyle: (SetupStyle style) => _setStyle(style == _style ? null : style),
        ),
        body: PrismRefresh(
          onRefresh: context.read<SetupsListCubit>().refresh,
          child: SetupsPager(
            onNearEnd: context.read<SetupsListCubit>().loadMore,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.sm)),
                ..._content(context, state),
                if (state.setups?.isNotEmpty ?? false)
                  const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.bottomBarClearance)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, SetupsListState state) {
    final AppLocalizations l10n = context.l10n;
    final List<HomeSetup>? setups = state.setups;
    if (setups == null) {
      if (!state.failed) return const <Widget>[SetupsSliverSkeleton()];
      return <Widget>[
        SliverFillRemaining(
          child: GlintState(
            kind: GlintStateKind.error,
            title: l10n.setupsLoadError,
            body: l10n.wallpaperCheckConnection,
            actionLabel: l10n.wallpaperTryAgain,
            onAction: context.read<SetupsListCubit>().load,
          ),
        ),
      ];
    }
    if (setups.isEmpty) return <Widget>[SliverFillRemaining(child: _empty(context, state))];
    final bool plain = state.facet == null;
    final HomeSetup? pick = plain && state.sort == SetupSort.newest ? setupOfTheWeek(setups) : null;
    return <Widget>[
      if (plain) const SliverToBoxAdapter(child: _UnfinishedRow()),
      if (pick != null)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
          sliver: SliverToBoxAdapter(child: SetupOfTheWeekCard(setup: pick)),
        ),
      SetupsSliverGrid(
        setups: pick == null ? setups : <HomeSetup>[...setups.where((HomeSetup s) => s.id != pick.id)],
        surface: 'tab',
        showPlatform: state.platform == null,
      ),
      if (state.loadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(PrismSpace.lg),
            child: Center(child: PrismSpinner()),
          ),
        ),
    ];
  }

  Widget _empty(BuildContext context, SetupsListState state) {
    final AppLocalizations l10n = context.l10n;
    if (state.platform != null) {
      return GlintState(
        kind: GlintStateKind.empty,
        title: l10n.setupsEmptyTitle,
        body: l10n.setupsEmptyPhoneBody(state.platform!.label(l10n)),
        actionLabel: l10n.setupsShowAllPhones,
        onAction: () => _setPlatform(null),
      );
    }
    return GlintState(
      kind: GlintStateKind.empty,
      title: l10n.setupsEmptyTitle,
      body: l10n.setupsEmptyBody,
      actionLabel: l10n.setupsShareTitle,
      onAction: () => context.router.root.push(ShareSetupRoute()),
    );
  }
}

/// The most saved of the newest setups, when it went live in the last seven days and has a few to beat.
/// ponytail: it looks at the loaded page only. Pick it on the server when a week brings more than a page of setups.
@visibleForTesting
HomeSetup? setupOfTheWeek(List<HomeSetup> newest, {DateTime? now}) {
  final DateTime since = (now ?? DateTime.now()).subtract(const Duration(days: 7));
  final List<HomeSetup> fresh = <HomeSetup>[
    ...newest.where((HomeSetup s) => s.lock != null && (s.approvedAt?.isAfter(since) ?? false)),
  ];
  if (newest.length < 4 || fresh.isEmpty) return null;
  return fresh.reduce((HomeSetup a, HomeSetup b) => b.saveCount > a.saveCount ? b : a);
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.platform, required this.style, required this.onPlatform, required this.onStyle});

  final SetupPlatform? platform;
  final SetupStyle? style;
  final VoidCallback onPlatform;
  final ValueChanged<SetupStyle> onStyle;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final double tap = prismTapTarget(context);
    return SizedBox(
      height: tap > MediaQuery.textScalerOf(context).scale(30) ? tap : MediaQuery.textScalerOf(context).scale(30),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: PrismSpace.pageInsets,
        children: <Widget>[
          PrismChip(
            // It opens a list, so it shows an arrow and not a phone.
            icon: PrismIcons.expandMore,
            label: platform?.label(l10n) ?? l10n.setupsPlatformAll,
            onTap: onPlatform,
          ),
          for (final SetupStyle value in SetupStyle.values) ...<Widget>[
            const SizedBox(width: PrismSpace.xs),
            PrismChip(label: value.label(l10n), selected: value == style, onTap: () => onStyle(value)),
          ],
        ],
      ),
    );
  }
}

/// "Finish Night Harvest": back to a checklist the user started.
class _UnfinishedRow extends StatelessWidget {
  const _UnfinishedRow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<SetupProgress>>(
    valueListenable: getIt<SetupProgressStore>(),
    builder: (BuildContext context, _, _) {
      final SetupProgress? going = getIt<SetupProgressStore>().unfinished;
      if (going == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.md),
        child: PrismGroup(
          children: <Widget>[
            PrismRow(
              leading: SizedBox(
                width: 40,
                height: 56,
                child: SetupPicture(url: going.thumbUrl, radius: PrismRadius.xs),
              ),
              title: context.l10n.setupsFinish(going.name),
              subtitle: context.l10n.setupsStepsDone(going.done.length, going.total),
              onTap: () {
                PrismHaptics.tap();
                unawaited(context.router.root.push(SetupStepsRoute(setupId: going.setupId)));
              },
            ),
          ],
        ),
      );
    },
  );
}

/// The wide card on top of the tab: both screens of one setup over its wallpaper.
class SetupOfTheWeekCard extends StatelessWidget {
  const SetupOfTheWeekCard({super.key, required this.setup});

  final HomeSetup setup;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final SetupScreen lock = setup.lock ?? setup.home;
    final SetupWallpaper wall = setup.wallpaper;
    final String backdrop = wall is PrismSetupWallpaper && wall.thumbUrl.isNotEmpty ? wall.thumbUrl : lock.thumbUrl;
    TextStyle white(TextStyle style) => style.copyWith(color: PrismColors.onPrimary);
    return PressScale(
      scale: 0.98,
      child: Semantics(
        button: true,
        label: l10n.setupsWeekLabel(setup.name, setup.creatorName),
        child: GestureDetector(
          onTap: () => openSetup(context, setup, surface: 'setup_of_the_week'),
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(PrismRadius.card),
              child: SizedBox(
                height: 300,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    PrismImageTile(url: backdrop),
                    ColoredBox(color: PrismColors.imageScrim.withValues(alpha: 0.5)),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        PrismSpace.cardPadding,
                        PrismSpace.cardPadding,
                        0,
                        0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.3,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(l10n.setupsWeek, style: white(PrismTextStyles.caption(context))),
                                      Text(
                                        setup.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: white(PrismTextStyles.sheetHeadline(context)),
                                      ),
                                      Text(
                                        setup.creatorName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: white(PrismTextStyles.caption(context)),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: PrismSpace.md),
                                Expanded(child: _screen(lock.thumbUrl, 92)),
                              ],
                            ),
                          ),
                          const SizedBox(width: PrismSpace.sm),
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: PrismSpace.cardPadding),
                            child: _screen(setup.home.fullUrl, 150),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A phone that runs off the bottom edge of the card.
  Widget _screen(String url, double width) => SizedBox(
    width: width,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: SizedBox(
          height: width / setupTileAspect,
          child: SetupPicture(url: url, radius: PrismRadius.sm),
        ),
      ),
    ),
  );
}
