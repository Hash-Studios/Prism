import 'package:Prism/core/color/prism_palette.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/platform/wallpaper_capability.dart';
import 'package:Prism/core/widgets/prism/prism_button.dart';
import 'package:Prism/core/widgets/prism/prism_chip.dart';
import 'package:Prism/core/widgets/prism/prism_row.dart';
import 'package:Prism/core/widgets/prism_sheet.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/user_search/data/search_filters.dart';
import 'package:Prism/features/user_search/views/widgets/palette_swatch.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Shortest side, in pixels, offered by the "Min resolution" choices. `null` is "Any".
const List<int?> searchResolutionChoices = <int?>[null, 1080, 1440, 2160];

/// `<width>x<height>` for a minimum shortest side. Portrait asks for a 9:16 wallpaper, so 1080 becomes `1080x1920`.
/// Without the portrait filter only the shortest side is bounded, so landscape wallpapers still match.
String? minResolutionFor({required int? shortSide, required bool portraitOnly}) {
  if (shortSide == null) {
    return null;
  }
  final int longSide = portraitOnly ? (shortSide * 16 / 9).round() : shortSide;
  return '${shortSide}x$longSide';
}

/// The shortest side that [filters] ask for, or `null` for "Any".
int? shortSideOf(SearchFilters filters) {
  final RegExpMatch? match = RegExp(r'^\s*(\d+)\s*[xX]\s*(\d+)\s*$').firstMatch(filters.minResolution ?? '');
  if (match == null) {
    return null;
  }
  final int width = int.parse(match.group(1)!);
  final int height = int.parse(match.group(2)!);
  return width < height ? width : height;
}

/// [SearchFilters] after the user picks [portraitOnly], [shortSide], [sort], [color], [depthOnly], [source] and
/// [kinds] in the sheet. [spatialOnly] comes from the Spatial row, which the sheet keeps unless Depth Effect is turned
/// on.
SearchFilters buildSearchFilters({
  required bool portraitOnly,
  required int? shortSide,
  required SearchSort sort,
  PrismPaletteColor? color,
  bool depthOnly = false,
  bool spatialOnly = false,
  SearchSource source = SearchSource.all,
  Set<PrismWallKind> kinds = const <PrismWallKind>{},
}) {
  return SearchFilters(
    portraitOnly: portraitOnly,
    minResolution: minResolutionFor(shortSide: shortSide, portraitOnly: portraitOnly),
    sort: sort,
    color: color,
    depthOnly: depthOnly,
    spatialOnly: spatialOnly && !depthOnly,
    source: source,
    kinds: kinds,
  );
}

/// The chip label of a Prism wall kind.
String prismWallKindLabel(AppLocalizations l10n, PrismWallKind kind) => switch (kind) {
  PrismWallKind.live => l10n.searchKindLive,
  PrismWallKind.desktop => l10n.searchKindDesktop,
  PrismWallKind.lightDark => l10n.searchKindLightDark,
};

String _sortLabel(AppLocalizations l10n, SearchSort sort) => switch (sort) {
  SearchSort.relevance => l10n.accountRelevance,
  SearchSort.latest => l10n.accountLatest,
  SearchSort.toplist => l10n.accountTop,
  SearchSort.homeFit => l10n.homeFitSort,
};

String _resolutionLabel(AppLocalizations l10n, int? shortSide) => switch (shortSide) {
  null => l10n.accountAnyResolution,
  1080 => l10n.accountResolution1080,
  1440 => l10n.accountResolution1440,
  _ => l10n.accountResolution4k,
};

/// Opens the filter sheet. Returns the chosen filters, or `null` when the sheet is dismissed.
Future<SearchFilters?> showSearchFilterSheet(BuildContext context, SearchFilters current) {
  return showPrismSheet<SearchFilters>(
    context,
    // The Search tab has its own navigator under the floating nav bar; the root one puts the sheet above it.
    useRootNavigator: true,
    routeName: 'search_filter_sheet',
    builder: (BuildContext sheetContext) => ValueListenableBuilder<int>(
      valueListenable: personalizedFeedSettingsRevision,
      builder: (_, _, _) => _SearchFilterSheet(initial: current),
    ),
  );
}

class _SearchFilterSheet extends StatefulWidget {
  const _SearchFilterSheet({required this.initial});

  final SearchFilters initial;

  @override
  State<_SearchFilterSheet> createState() => _SearchFilterSheetState();
}

class _SearchFilterSheetState extends State<_SearchFilterSheet> {
  late bool _portraitOnly = widget.initial.portraitOnly;
  late int? _shortSide = shortSideOf(widget.initial);
  late SearchSort _sort = widget.initial.sort;
  SearchSort get _availableSort =>
      _sort == SearchSort.homeFit && HomeFit.current == null ? SearchSort.relevance : _sort;
  late PrismPaletteColor? _color = widget.initial.color;
  late bool _depthOnly = widget.initial.depthOnly;
  late SearchSource _source = widget.initial.source;
  late Set<PrismWallKind> _kinds = widget.initial.kinds;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle heading = PrismTextStyles.caption(context);
    Widget chip({required String label, required bool selected, required VoidCallback onSelected}) =>
        PrismChip(label: label, selected: selected, onTap: onSelected);
    final PrismPaletteColor accentMatch = nearestPaletteColor(scheme.primary);
    return PrismSheetBody(
      title: context.l10n.accountSearchFilters,
      trailingAction: PrismSheetAction(
        label: context.l10n.searchFilterClearAll,
        onTap: () => Navigator.of(context).pop(const SearchFilters()),
      ),
      actions: <Widget>[
        PrismButton(
          label: context.l10n.accountApply,
          expand: true,
          onPressed: () => Navigator.of(context).pop(
            buildSearchFilters(
              portraitOnly: _portraitOnly,
              shortSide: _shortSide,
              sort: _availableSort,
              color: _color,
              depthOnly: _depthOnly,
              spatialOnly: widget.initial.spatialOnly,
              source: _source,
              kinds: _kinds,
            ),
          ),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          PrismSwitchRow(
            padding: const EdgeInsets.symmetric(vertical: PrismSpace.xs),
            title: context.l10n.accountPortraitOnly,
            value: _portraitOnly,
            onChanged: (value) => setState(() => _portraitOnly = value),
          ),
          if (showDepthEffectUi)
            PrismSwitchRow(
              padding: const EdgeInsets.symmetric(vertical: PrismSpace.xs),
              title: context.l10n.accountDepthEffect,
              subtitle: context.l10n.accountSubjectCanSitInFrontOfClock,
              value: _depthOnly,
              onChanged: (value) => setState(() => _depthOnly = value),
            ),
          const SizedBox(height: PrismSpace.xs),
          Text(context.l10n.accountMinResolution, style: heading),
          const SizedBox(height: PrismSpace.xs),
          Wrap(
            spacing: PrismSpace.xs,
            children: <Widget>[
              for (final int? shortSide in searchResolutionChoices)
                chip(
                  label: _resolutionLabel(context.l10n, shortSide),
                  selected: _shortSide == shortSide,
                  onSelected: () => setState(() => _shortSide = shortSide),
                ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          Text(context.l10n.accountSort, style: heading),
          const SizedBox(height: PrismSpace.xs),
          Wrap(
            spacing: PrismSpace.xs,
            children: <Widget>[
              for (final sort in SearchSort.values)
                if (sort != SearchSort.homeFit || HomeFit.current != null)
                  chip(
                    label: _sortLabel(context.l10n, sort),
                    selected: _availableSort == sort,
                    onSelected: () => setState(() => _sort = sort),
                  ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          Text(context.l10n.accountColour, style: heading),
          const SizedBox(height: PrismSpace.xxs),
          Wrap(
            children: <Widget>[
              for (final PrismPaletteColor entry in prismPalette)
                PaletteSwatch(
                  color: entry,
                  selected: _color == entry,
                  onTap: () => setState(() => _color = _color == entry ? null : entry),
                ),
            ],
          ),
          const SizedBox(height: PrismSpace.xxs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrismChip(
              label: context.l10n.accountMyAccent,
              selected: _color == accentMatch,
              leading: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
                child: const SizedBox(width: 14, height: 14),
              ),
              onTap: () => setState(() => _color = accentMatch),
            ),
          ),
          const SizedBox(height: PrismSpace.md),
          Text(context.l10n.searchFilterPrismSection, style: heading),
          const SizedBox(height: PrismSpace.xs),
          Wrap(
            spacing: PrismSpace.xs,
            children: <Widget>[
              for (final PrismWallKind kind in PrismWallKind.values)
                chip(
                  label: prismWallKindLabel(context.l10n, kind),
                  selected: _kinds.contains(kind),
                  onSelected: () => setState(
                    () => _kinds = _kinds.contains(kind)
                        ? (<PrismWallKind>{..._kinds}..remove(kind))
                        : <PrismWallKind>{..._kinds, kind},
                  ),
                ),
            ],
          ),
          // A kind filter shows Prism walls only, so the switch is on. Turning it off turns the kinds off too.
          PrismSwitchRow(
            padding: const EdgeInsets.symmetric(vertical: PrismSpace.xs),
            title: context.l10n.searchFilterPrismOnly,
            subtitle: context.l10n.searchFilterPrismOnlySubtitle,
            value: _source == SearchSource.prism || _kinds.isNotEmpty,
            onChanged: (value) => setState(() {
              _source = value ? SearchSource.prism : SearchSource.all;
              if (!value) _kinds = const <PrismWallKind>{};
            }),
          ),
        ],
      ),
    );
  }
}
