import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/home_fit/views/home_fit_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// The "Fits my Home Screen" rows in the Tune sheet. Nothing when the flag is off.
class HomeFitTuneSection extends StatefulWidget {
  const HomeFitTuneSection({super.key, this.settings, this.openSheet = showHomeFitSheet});

  /// Defaults to the app-wide settings.
  final SettingsLocalDataSource? settings;
  final Future<bool> Function(BuildContext context) openSheet;

  @override
  State<HomeFitTuneSection> createState() => _HomeFitTuneSectionState();
}

class _HomeFitTuneSectionState extends State<HomeFitTuneSection> {
  late final SettingsLocalDataSource _settings = widget.settings ?? getIt<SettingsLocalDataSource>();

  Future<void> _setSort(bool on) async {
    if (on && HomeFit.mask(_settings) == null) {
      if (!await widget.openSheet(context)) return;
    }
    await HomeFit.setFeedSort(_settings, on);
    unawaited(analytics.track(HomeFitSortChangedEvent(surface: 'feed', enabled: on)));
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    await widget.openSheet(context);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!HomeFit.enabled) return const SizedBox.shrink();
    final AppLocalizations l10n = context.l10n;
    final bool hasMask = HomeFit.mask(_settings) != null;
    return Padding(
      padding: const EdgeInsets.only(top: PrismSpace.xl),
      child: PrismGroup(
        children: <Widget>[
          PrismSwitchRow(
            icon: Icons.grid_view_rounded,
            title: l10n.homeFitSort,
            subtitle: l10n.homeFitSortSubtitle,
            value: HomeFit.feedSort(_settings),
            onChanged: (on) => unawaited(_setSort(on)),
          ),
          PrismRow(
            icon: Icons.add_to_home_screen_rounded,
            title: hasMask ? l10n.homeFitChange : l10n.homeFitSetUp,
            onTap: () => unawaited(_open()),
          ),
        ],
      ),
    );
  }
}

/// "82% fit" on the detail page, for the saved Home Screen. Nothing while it loads, when the flag is off, or when the
/// user has not saved a Home Screen.
class HomeFitBadge extends StatefulWidget {
  const HomeFitBadge({super.key, required this.thumbnailUrl, this.mask, this.scorer});

  final String thumbnailUrl;

  /// Defaults to [HomeFit.current].
  final HomeScreenMask? mask;

  /// Defaults to [WallFitScorer.instance].
  final WallFitScorer? scorer;

  @override
  State<HomeFitBadge> createState() => _HomeFitBadgeState();
}

class _HomeFitBadgeState extends State<HomeFitBadge> {
  Future<int?>? _score;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HomeFitBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thumbnailUrl != widget.thumbnailUrl) _load();
  }

  void _load() {
    final HomeScreenMask? mask = widget.mask ?? HomeFit.current;
    _score = mask == null ? null : (widget.scorer ?? WallFitScorer.instance).scoreOf(widget.thumbnailUrl, mask);
    _score?.then((score) {
      if (score != null) unawaited(analytics.track(HomeFitBadgeShownEvent(scoreBucket: score ~/ 20 * 20)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final Future<int?>? score = _score;
    if (score == null) return const SizedBox.shrink();
    return FutureBuilder<int?>(
      future: score,
      builder: (context, snapshot) {
        final int? value = snapshot.data;
        if (value == null) return const SizedBox.shrink();
        final AppLocalizations l10n = context.l10n;
        final ColorScheme cs = Theme.of(context).colorScheme;
        return Tooltip(
          message: l10n.homeFitBadgeTooltip,
          child: Semantics(
            label: '${l10n.homeFitBadge(value)}. ${l10n.homeFitBadgeTooltip}',
            excludeSemantics: true,
            child: Container(
              key: const ValueKey<String>('home-fit-badge'),
              padding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm, vertical: PrismSpace.xxs),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(PrismRadius.xs),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.add_to_home_screen_rounded, size: 14, color: cs.primary),
                  const SizedBox(width: PrismSpace.xxs),
                  Text(l10n.homeFitBadge(value), style: PrismTextStyles.caption(context).copyWith(color: cs.primary)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The user's own Home Screen over the wall: each icon and widget cell cut out of the session screenshot. Without a
/// screenshot in memory (a new app session) the cells show as soft glass shapes.
class HomeFitIconsLayer extends StatelessWidget {
  const HomeFitIconsLayer({super.key, required this.mask, this.shot});

  final HomeScreenMask mask;
  final ui.Image? shot;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _IconsPainter(mask, shot, Theme.of(context).colorScheme.surface.withValues(alpha: 0.45)),
      size: Size.infinite,
    ),
  );
}

class _IconsPainter extends CustomPainter {
  _IconsPainter(this.mask, this.shot, this.glassColor);

  final HomeScreenMask mask;
  final ui.Image? shot;

  /// The soft shape for a widget, the dock, and an icon with no screenshot.
  final Color glassColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double aspect = size.height / size.width;
    final HomeLayout layout = mask.layout;
    final ui.Image? image = shot;
    final Paint glass = Paint()..color = glassColor;
    Rect toScreen(Rect f) =>
        Rect.fromLTRB(f.left * size.width, f.top * size.height, f.right * size.width, f.bottom * size.height);
    Rect toShot(ui.Image image, Rect f) =>
        Rect.fromLTRB(f.left * image.width, f.top * image.height, f.right * image.width, f.bottom * image.height);

    void glassShape(Rect fraction, double radius) {
      final Rect dst = toScreen(fraction);
      canvas.drawRRect(RRect.fromRectAndRadius(dst, Radius.circular(radius * dst.shortestSide)), glass);
    }

    Rect? widgets;
    for (int i = 0; i < mask.cells.length; i++) {
      if (mask.cells[i] == HomeCell.widget) {
        final Rect cell = layout.iconRect(i, aspect).inflate(0.012);
        widgets = widgets?.expandToInclude(cell) ?? cell;
      }
    }
    // ponytail: widgets draw as one glass block. The mask does not say where one widget ends and the next starts, so
    // their pixels are not cut out. Store block ids in the mask if users want real widgets here.
    if (widgets != null) glassShape(widgets, 0.12);
    glassShape(layout.dock, 0.25);

    for (int i = 0; i < mask.cells.length; i++) {
      if (mask.cells[i] != HomeCell.icon) continue;
      final Rect icon = layout.iconRect(i, aspect);
      if (image == null) {
        glassShape(icon, 0.225);
        continue;
      }
      final Rect dst = toScreen(icon);
      canvas
        ..save()
        ..clipRRect(RRect.fromRectAndRadius(dst, Radius.circular(0.225 * dst.shortestSide)))
        ..drawImageRect(image, toShot(image, icon), dst, Paint()..filterQuality = FilterQuality.medium)
        ..restore();
      // The label: only its light text, so the old wallpaper behind it does not come along.
      final Rect label = layout.labelRect(i, aspect);
      canvas.drawImageRect(
        image,
        toShot(image, label),
        toScreen(label),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = _textOnly,
      );
    }
  }

  /// White, with alpha from the pixel's brightness: light text stays, a dark or mid background drops out.
  static const ColorFilter _textOnly = ColorFilter.matrix(<double>[
    0, 0, 0, 0, 255, //
    0, 0, 0, 0, 255, //
    0, 0, 0, 0, 255, //
    0.85, 2.86, 0.29, 0, -510, //
  ]);

  @override
  bool shouldRepaint(_IconsPainter old) =>
      old.mask != mask || !identical(old.shot, shot) || old.glassColor != glassColor;
}
