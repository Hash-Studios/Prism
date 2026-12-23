import 'dart:async';
import 'dart:ui' as ui;

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/persistence/data_sources/settings_local_data_source.dart';
import 'package:Prism/core/personalization/personalized_feed_settings.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/home_fit/views/home_fit_sheet.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/logger/logger.dart';
import 'package:Prism/theme/toasts.dart' as toasts;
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
    if (!HomeFit.enabled || (on && HomeFit.mask(_settings) == null)) return;
    try {
      await HomeFit.setFeedSort(_settings, on);
    } catch (error) {
      logger.w('[HomeFit] feed sort write failed: ${error.runtimeType}');
      if (mounted) toasts.error(context.l10n.accountSomethingWentWrongTryAgain);
      return;
    }
    if (!HomeFit.enabled) return;
    unawaited(analytics.track(HomeFitSortChangedEvent(surface: 'feed', enabled: on)));
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    await widget.openSheet(context);
    if (mounted) setState(() {});
  }

  /// A late Remote Config fetch can turn the flag on or off while the Tune sheet is open, with or without a saved mask.
  static final Listenable _changes = Listenable.merge(<Listenable>[
    personalizedFeedSettingsRevision,
    HomeFit.flagRevision,
  ]);

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _changes, builder: (context, _) => _rows(context));

  Widget _rows(BuildContext context) {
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

/// [HomeFitBadge] for the Home Screen saved in the app-wide settings. It stays listening while the flag is off, so a
/// late Remote Config fetch that turns the flag on or off shows or hides the badge.
class HomeFitSavedBadge extends StatelessWidget {
  const HomeFitSavedBadge({super.key, required this.thumbnailUrl, this.itemId});

  final String thumbnailUrl;
  final String? itemId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: personalizedFeedSettingsRevision,
    builder: (context, _, _) {
      final HomeScreenMask? mask = HomeFit.current;
      return mask == null
          ? const SizedBox.shrink()
          : HomeFitBadge(thumbnailUrl: thumbnailUrl, mask: mask, itemId: itemId);
    },
  );
}

/// "82% fit" on the detail page, for the saved Home Screen. Nothing while it loads, when the flag is off, or when the
/// user has not saved a Home Screen.
class HomeFitBadge extends StatefulWidget {
  const HomeFitBadge({super.key, required this.thumbnailUrl, this.mask, this.scorer, this.itemId});

  final String thumbnailUrl;

  /// Defaults to [HomeFit.current].
  final HomeScreenMask? mask;

  /// Defaults to [WallFitScorer.instance].
  final WallFitScorer? scorer;
  final String? itemId;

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
    if (oldWidget.thumbnailUrl != widget.thumbnailUrl || oldWidget.mask != widget.mask) _load();
  }

  @override
  void dispose() {
    _score = null;
    super.dispose();
  }

  void _load() {
    final HomeScreenMask? mask = HomeFit.enabled ? widget.mask ?? HomeFit.current : null;
    final Future<int?>? score = mask == null
        ? null
        : (widget.scorer ?? WallFitScorer.instance).scoreOf(widget.thumbnailUrl, mask);
    _score = score;
    // Only the score still on screen counts as shown: a wall or mask swapped mid-load, or a closed page, reports nothing.
    score?.then((value) {
      if (value != null && identical(_score, score) && HomeFit.enabled) {
        unawaited(analytics.track(HomeFitBadgeShownEvent(scoreBucket: value ~/ 20 * 20, itemId: widget.itemId)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final Future<int?>? score = _score;
    if (score == null) return const SizedBox.shrink();
    return FutureBuilder<int?>(
      future: score,
      builder: (context, snapshot) {
        final int? value = snapshot.connectionState == ConnectionState.done ? snapshot.data : null;
        // The flag can turn off while the score loads.
        if (value == null || !HomeFit.enabled) return const SizedBox.shrink();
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
class HomeFitIconsLayer extends StatefulWidget {
  const HomeFitIconsLayer({super.key, required this.mask, this.shot});

  final HomeScreenMask mask;
  final ui.Image? shot;

  @override
  State<HomeFitIconsLayer> createState() => _HomeFitIconsLayerState();
}

class _HomeFitIconsLayerState extends State<HomeFitIconsLayer> {
  late ui.Image? _shot = widget.shot?.clone();

  @override
  void didUpdateWidget(HomeFitIconsLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.shot, widget.shot)) {
      _shot?.dispose();
      _shot = widget.shot?.clone();
    }
  }

  @override
  void dispose() {
    _shot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _IconsPainter(widget.mask, _shot, Theme.of(context).colorScheme.surface.withValues(alpha: 0.45)),
      size: Size.infinite,
    ),
  );
}

/// One rect per group of widget cells that touch (up, down, left, right), as screen fractions. Far apart widgets stay
/// apart instead of being joined by one big rect.
List<Rect> homeFitWidgetBlocks(HomeScreenMask mask, double aspect) {
  final HomeLayout layout = mask.layout;
  final Set<int> todo = <int>{
    for (int i = 0; i < mask.cells.length; i++)
      if (mask.cells[i] == HomeCell.widget) i,
  };
  final List<Rect> blocks = <Rect>[];
  while (todo.isNotEmpty) {
    final List<int> stack = <int>[todo.first];
    todo.remove(stack.first);
    Rect? block;
    while (stack.isNotEmpty) {
      final int i = stack.removeLast();
      final Rect cell = layout.iconRect(i, aspect).inflate(0.012);
      block = block?.expandToInclude(cell) ?? cell;
      final int col = i % layout.cols;
      for (final int n in <int>[
        if (i >= layout.cols) i - layout.cols,
        i + layout.cols,
        if (col > 0) i - 1,
        if (col < layout.cols - 1) i + 1,
      ]) {
        if (todo.remove(n)) stack.add(n);
      }
    }
    blocks.add(block!);
  }
  return blocks;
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

    // ponytail: each touching run of widget cells draws as one glass block. The mask does not say where one widget
    // ends and the next starts, so their pixels are not cut out. Store block ids in the mask if users want real widgets.
    for (final Rect block in homeFitWidgetBlocks(mask, aspect)) {
      glassShape(block, 0.12);
    }
    glassShape(layout.dock, 0.25);

    for (int i = 0; i < mask.cells.length; i++) {
      if (mask.cells[i] != HomeCell.icon) continue;
      final Rect icon = layout.iconRect(i, aspect);
      if (image == null) {
        glassShape(icon, 0.225);
        continue;
      }
      final double shotAspect = image.height / image.width;
      final Rect dst = toScreen(icon);
      canvas
        ..save()
        ..clipRRect(RRect.fromRectAndRadius(dst, Radius.circular(0.225 * dst.shortestSide)))
        ..drawImageRect(
          image,
          toShot(image, layout.iconRect(i, shotAspect)),
          dst,
          Paint()..filterQuality = FilterQuality.medium,
        )
        ..restore();
      // The label: only its light text, so the old wallpaper behind it does not come along.
      final Rect label = layout.labelRect(i, aspect);
      canvas.drawImageRect(
        image,
        toShot(image, layout.labelRect(i, shotAspect)),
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
