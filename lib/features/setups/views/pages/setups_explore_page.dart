import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/data/setups_repository.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_lists.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// Ways into the setups: a search field, then shelves by style, icons, colour and the apps people use.
@RoutePage()
class SetupsExplorePage extends StatefulWidget {
  const SetupsExplorePage({super.key, this.platform});

  /// The phone the Setups tab showed. Null means every phone.
  final SetupPlatform? platform;

  @override
  State<SetupsExplorePage> createState() => _SetupsExplorePageState();
}

class _SetupsExplorePageState extends State<SetupsExplorePage> {
  /// ponytail: the shelves come from the newest setups, in one read. Count them on the server when there are more.
  static const int _sample = 60;
  static const Duration _typingPause = Duration(milliseconds: 350);

  final SetupsRepository _repository = getIt<SetupsRepository>();
  final TextEditingController _search = TextEditingController();
  late Future<List<HomeSetup>> _newest = _load();
  Future<List<HomeSetup>>? _results;
  Timer? _pause;

  Future<List<HomeSetup>> _load() async => (await _repository.list(platform: widget.platform, limit: _sample)).setups;

  @override
  void dispose() {
    _pause?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    _pause?.cancel();
    if (setupWords(text).isEmpty) {
      setState(() => _results = null);
      return;
    }
    _pause = Timer(_typingPause, _runSearch);
  }

  void _runSearch() {
    if (!mounted) return;
    final Future<List<HomeSetup>> results = _repository.search(_search.text);
    setState(() => _results = results);
    unawaited(
      results.then<void>(
        // The number of results, not the words: people type names.
        (List<HomeSetup> found) =>
            analytics.track(SetupsFilteredEvent(kind: 'search', value: found.isEmpty ? 'none' : 'found')),
        onError: (Object error, StackTrace stackTrace) =>
            logger.w('[Setups] search failed', error: error, stackTrace: stackTrace),
      ),
    );
  }

  void _openShelf(String kind, String title, SetupFacet facet) {
    PrismHaptics.tap();
    unawaited(analytics.track(SetupsFilteredEvent(kind: kind, value: facet.value)));
    unawaited(context.router.push(SetupShelfRoute(title: title, facet: facet, platform: widget.platform)));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return PrismPage(
      title: l10n.setupsExplore,
      maxContentWidth: double.infinity,
      headerBottom: Padding(
        padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.sm),
        child: PrismTextField(
          controller: _search,
          hint: l10n.setupsSearchHint,
          prefixIcon: PrismIcons.search,
          textInputAction: TextInputAction.search,
          onChanged: _onTyped,
          onSubmitted: (_) {
            _pause?.cancel();
            if (setupWords(_search.text).isNotEmpty) _runSearch();
          },
        ),
      ),
      body: _results == null
          ? _future(_newest, _shelves, retry: () => setState(() => _newest = _load()))
          : _future(_results!, _found, retry: _runSearch),
    );
  }

  Widget _future(
    Future<List<HomeSetup>> future,
    Widget Function(BuildContext context, List<HomeSetup> setups) builder, {
    required VoidCallback retry,
  }) => FutureBuilder<List<HomeSetup>>(
    future: future,
    builder: (BuildContext context, AsyncSnapshot<List<HomeSetup>> snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const CustomScrollView(slivers: <Widget>[SetupsSliverSkeleton()]);
      }
      if (snapshot.hasError) {
        return GlintState(
          kind: GlintStateKind.error,
          title: context.l10n.setupsLoadError,
          body: context.l10n.wallpaperCheckConnection,
          actionLabel: context.l10n.wallpaperTryAgain,
          onAction: retry,
        );
      }
      return builder(context, snapshot.requireData);
    },
  );

  Widget _found(BuildContext context, List<HomeSetup> setups) {
    if (setups.isEmpty) {
      return GlintState(
        kind: GlintStateKind.empty,
        title: context.l10n.setupsSearchEmptyTitle,
        body: context.l10n.setupsSearchEmptyBody,
      );
    }
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: <Widget>[
        SetupsSliverGrid(setups: setups, surface: 'search', showPlatform: true),
        const SliverToBoxAdapter(child: SizedBox(height: PrismSpace.xxl)),
      ],
    );
  }

  Widget _shelves(BuildContext context, List<HomeSetup> setups) {
    final AppLocalizations l10n = context.l10n;
    if (setups.isEmpty) {
      return GlintState(
        kind: GlintStateKind.empty,
        title: l10n.setupsEmptyTitle,
        body: l10n.setupsEmptyBody,
        actionLabel: l10n.setupsShareTitle,
        onAction: () => context.router.push(ShareSetupRoute()),
      );
    }
    final List<(SetupStyle, List<HomeSetup>)> styles = <(SetupStyle, List<HomeSetup>)>[
      for (final SetupStyle style in SetupStyle.values)
        if (setups.where((HomeSetup s) => s.styles.contains(style)).take(2).toList() case final List<HomeSetup> two
            when two.isNotEmpty)
          (style, two),
    ];
    final List<(SetupPart, int)> icons = _count(<List<SetupPart>>[
      for (final HomeSetup setup in setups) <SetupPart>[?setup.icons],
    ]);
    final List<(SetupPart, int)> apps = _count(<List<SetupPart>>[
      for (final HomeSetup setup in setups)
        <SetupPart>[
          if (setup.launcher.isNotEmpty) SetupPart(setup.launcher),
          ...setup.widgets.where((SetupPart widget) => !widget.builtIn),
        ],
    ]);
    final Set<String> colors = <String>{for (final HomeSetup setup in setups) ...setup.colors};
    Widget section(String title, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PrismSectionHeader(title: title),
        child,
      ],
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrismSpace.page, 0, PrismSpace.page, PrismSpace.xxl),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: <Widget>[
        if (styles.isNotEmpty) ...<Widget>[
          const SizedBox(height: PrismSpace.xs),
          GridView.count(
            crossAxisCount: (MediaQuery.sizeOf(context).width / 180).floor().clamp(2, 6),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: PrismSpace.xs,
            crossAxisSpacing: PrismSpace.xs,
            childAspectRatio: 1.1,
            children: <Widget>[
              for (final (SetupStyle style, List<HomeSetup> two) in styles)
                _StyleCard(
                  label: style.label(l10n),
                  setups: two,
                  onTap: () => _openShelf('style', style.label(l10n), SetupFacet.style(style)),
                ),
            ],
          ),
        ],
        if (icons.isNotEmpty)
          section(
            l10n.setupsIcons,
            Wrap(
              spacing: PrismSpace.xs,
              children: <Widget>[
                for (final (SetupPart look, _) in icons.take(12))
                  PrismChip(
                    label: iconLookLabel(look, l10n),
                    onTap: () => _openShelf('icons', iconLookLabel(look, l10n), SetupFacet.icons(look.name)),
                  ),
              ],
            ),
          ),
        if (colors.isNotEmpty)
          section(
            l10n.setupsColour,
            Wrap(
              spacing: PrismSpace.xs,
              runSpacing: PrismSpace.xs,
              children: <Widget>[
                for (final PrismPaletteColor color in prismPalette)
                  if (colors.contains(color.id))
                    _Swatch(
                      color: color,
                      onTap: () =>
                          _openShelf('color', prismPaletteColorDisplayName(color, l10n), SetupFacet.color(color.id)),
                    ),
              ],
            ),
          ),
        if (apps.isNotEmpty)
          section(
            l10n.setupsApps,
            PrismGroup(
              children: <Widget>[
                for (final (SetupPart app, int count) in apps.take(12))
                  PrismRow(
                    icon: PrismIcons.widgets,
                    title: app.name,
                    subtitle: l10n.setupsCount(count),
                    onTap: () => _openShelf('app', app.name, SetupFacet.app(app.name)),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// The parts with their number of uses, the most used first. "KWGT" and "kwgt" are one part.
  /// How many setups use each part. A setup with two widgets of one app counts once.
  static List<(SetupPart, int)> _count(Iterable<List<SetupPart>> setups) {
    final Map<String, (SetupPart, int)> counts = <String, (SetupPart, int)>{};
    for (final List<SetupPart> parts in setups) {
      final Set<String> counted = <String>{};
      for (final SetupPart part in parts) {
        final String key = setupWords(part.name).join('-');
        if (!counted.add(key)) continue;
        final (SetupPart, int)? seen = counts[key];
        counts[key] = (seen?.$1 ?? part, (seen?.$2 ?? 0) + 1);
      }
    }
    return counts.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({required this.label, required this.setups, required this.onTap});

  final String label;
  final List<HomeSetup> setups;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressScale(
    scale: 0.97,
    child: Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(PrismRadius.card),
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(PrismSpace.md, PrismSpace.sm, PrismSpace.md, PrismSpace.xs),
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTextStyles.cardTitle(context),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: PrismSpace.md),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: PrismSpace.xs,
                        children: <Widget>[
                          for (final (int i, HomeSetup setup) in setups.indexed)
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(top: i * PrismSpace.md),
                                child: _peek(setup.home.thumbUrl),
                              ),
                            ),
                          if (setups.length == 1) const Spacer(),
                        ],
                      ),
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

  /// The top of the screen. The rest runs off the card.
  Widget _peek(String url) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) => ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: SizedBox(
          height: box.maxWidth / setupTileAspect,
          child: SetupPicture(url: url, radius: PrismRadius.xs),
        ),
      ),
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.onTap});

  final PrismPaletteColor color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double tap = prismTapTarget(context);
    final String label = prismPaletteColorDisplayName(color, context.l10n);
    return PressScale(
      child: Semantics(
        button: true,
        label: label,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox.square(
              dimension: tap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(context).colorScheme.outline),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
