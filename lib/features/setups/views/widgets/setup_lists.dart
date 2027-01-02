import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_tile.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// Opens the page of [setup]. [surface] names the list it came from.
void openSetup(BuildContext context, HomeSetup setup, {required String surface}) {
  PrismHaptics.tap();
  unawaited(analytics.track(SetupOpenedEvent(setupId: setup.id, platform: setup.platform.name, surface: surface)));
  unawaited(context.router.root.push(HomeSetupRoute(setupId: setup.id, setup: setup)));
}

/// Two columns on a phone, more on a tablet. The grid size setting is for wallpapers: a screenshot in three columns is
/// too small to read.
SliverGridDelegate setupGridDelegate(BuildContext context) => PrismWallGrid.delegate(
  context,
  columns: (MediaQuery.sizeOf(context).width / 180).floor().clamp(2, 6),
  aspectRatio: setupTileAspect,
  spacing: PrismSpace.sm,
  footerHeight: SetupTile.captionHeight(context),
);

class SetupsSliverGrid extends StatelessWidget {
  const SetupsSliverGrid({super.key, required this.setups, required this.surface, this.showPlatform = false});

  final List<HomeSetup> setups;
  final String surface;

  /// Names the phone under each tile, for a list that mixes both kinds.
  final bool showPlatform;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return SliverPadding(
      padding: PrismWallGrid.padding,
      sliver: SliverGrid(
        gridDelegate: setupGridDelegate(context),
        delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
          final HomeSetup setup = setups[index];
          final SetupPart? icons = setup.icons;
          return SetupTile(
            key: ValueKey<String>(setup.id),
            setup: setup,
            caption: showPlatform || icons == null ? setup.platform.label(l10n) : iconLookLabel(icons, l10n),
            surface: surface,
            onTap: () => openSetup(context, setup, surface: surface),
          );
        }, childCount: setups.length),
      ),
    );
  }
}

/// Bones in the shape of the grid.
class SetupsSliverSkeleton extends StatelessWidget {
  const SetupsSliverSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: PrismSkeleton(
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: PrismWallGrid.padding,
        gridDelegate: setupGridDelegate(context),
        itemCount: 4,
        itemBuilder: (_, _) => Padding(
          padding: EdgeInsets.only(bottom: SetupTile.captionHeight(context)),
          child: const PrismBone(height: double.infinity, radius: PrismRadius.tile),
        ),
      ),
    ),
  );
}

/// One row of setups that scrolls sideways.
class SetupsRail extends StatelessWidget {
  const SetupsRail({super.key, required this.setups, required this.surface});

  final List<HomeSetup> setups;
  final String surface;

  static const double _width = 128;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _width / setupTileAspect + SetupTile.captionHeight(context),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: PrismSpace.pageInsets,
      itemCount: setups.length,
      separatorBuilder: (_, _) => const SizedBox(width: PrismSpace.sm),
      itemBuilder: (BuildContext context, int index) {
        final HomeSetup setup = setups[index];
        return SizedBox(
          width: _width,
          child: SetupTile(
            key: ValueKey<String>(setup.id),
            setup: setup,
            caption: setup.creatorName,
            surface: surface,
            showHeart: false,
            onTap: () => openSetup(context, setup, surface: surface),
          ),
        );
      },
    ),
  );
}

/// A titled rail that loads itself. It takes no space while it loads, when it is empty and when the read fails, so a
/// page that is about something else never shows an error for it.
class SetupsRailSection extends StatefulWidget {
  const SetupsRailSection({super.key, required this.title, required this.load, required this.surface, this.onSeeAll});

  final String title;
  final Future<List<HomeSetup>> Function() load;
  final String surface;
  final VoidCallback? onSeeAll;

  @override
  State<SetupsRailSection> createState() => _SetupsRailSectionState();
}

class _SetupsRailSectionState extends State<SetupsRailSection> {
  late final Future<List<HomeSetup>> _setups = Future<List<HomeSetup>>.sync(
    widget.load,
  ).catchError((Object _) => const <HomeSetup>[]);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HomeSetup>>(
    future: _setups,
    builder: (BuildContext context, AsyncSnapshot<List<HomeSetup>> snapshot) {
      final List<HomeSetup> setups = snapshot.data ?? const <HomeSetup>[];
      if (setups.isEmpty) return const SizedBox(width: double.infinity);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: PrismSpace.pageInsets,
            child: PrismSectionHeader(
              title: widget.title,
              actionLabel: widget.onSeeAll == null ? null : context.l10n.economySeeAll,
              onAction: widget.onSeeAll,
            ),
          ),
          SetupsRail(setups: setups, surface: widget.surface),
        ],
      );
    },
  );
}

/// Asks for the next page when the user is near the end of the list.
class SetupsPager extends StatelessWidget {
  const SetupsPager({super.key, required this.onNearEnd, required this.child});

  final VoidCallback onNearEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
    onNotification: (ScrollUpdateNotification notification) {
      final ScrollMetrics metrics = notification.metrics;
      if (metrics.axis == Axis.vertical && metrics.extentAfter < 2 * metrics.viewportDimension) onNearEnd();
      return false;
    },
    child: child,
  );
}
