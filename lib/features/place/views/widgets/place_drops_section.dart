import 'dart:async';

import 'package:Prism/analytics/analytics_service.dart';
import 'package:Prism/core/analytics/events/events.dart';
import 'package:Prism/core/di/injection.dart';
import 'package:Prism/core/router/app_router.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/place/data/place_repository.dart';
import 'package:Prism/features/place/domain/place_canvas.dart';
import 'package:Prism/features/place/place_config.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';

/// Drops: the final Prism Place wall, once its week has ended. Shows nothing while the flag is off or no frozen canvas
/// with a thumbnail exists.
class PlaceDropsSection extends StatefulWidget {
  const PlaceDropsSection({super.key});

  @override
  State<PlaceDropsSection> createState() => _PlaceDropsSectionState();
}

class _PlaceDropsSectionState extends State<PlaceDropsSection> {
  static const double _tileWidth = 104;
  static const double _phoneAspect = 90 / 195;

  PlaceCanvas? _canvas;
  AppLifecycleListener? _lifecycle;
  int _loadRequest = 0;

  @override
  void initState() {
    super.initState();
    if (PlaceConfig.enabled) unawaited(_load());
    // A week can end while the app is in the background, so look again when it comes back. The flag can turn on
    // after mount (Remote Config activates late), so listen either way; _load checks the flag.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_load()));
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!PlaceConfig.enabled) return;
    // Mount and resume reads can overlap: only the newest one may apply its result.
    final int request = ++_loadRequest;
    try {
      final PlaceCanvas? canvas = await getIt<PlaceRepository>().latestFrozen();
      if (request != _loadRequest) return;
      // No frozen canvas any more means the wall was taken down, so the tile goes away too.
      if (!mounted || (canvas == null && _canvas == null)) return;
      setState(() => _canvas = canvas);
    } catch (_) {
      // Drops still works without the final wall.
    }
  }

  @override
  Widget build(BuildContext context) {
    final PlaceCanvas? canvas = _canvas;
    if (!PlaceConfig.enabled ||
        canvas == null ||
        canvas.status != PlaceStatus.frozen ||
        canvas.thumbUrl.isEmpty ||
        canvas.contributors <= 0 ||
        canvas.placements <= 0) {
      return const SizedBox.shrink();
    }
    final AppLocalizations l10n = context.l10n;
    final String credits = l10n.placeCredits(canvas.contributors, canvas.placements);
    const BorderRadius radius = PrismWallGrid.tileRadius;
    final int memCacheHeight = (_tileWidth / _phoneAspect * MediaQuery.devicePixelRatioOf(context)).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PrismSectionHeader(
          title: l10n.placeFinalTitle,
          padding: const EdgeInsetsDirectional.fromSTEB(
            PrismWallGrid.margin + 4,
            PrismSpace.xl,
            PrismSpace.md,
            PrismSpace.xs,
          ),
        ),
        Padding(
          padding: PrismWallGrid.padding,
          child: Semantics(
            button: true,
            label: '${l10n.placeFinalTitle}, $credits',
            child: PressScale(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  unawaited(analytics.track(PlaceActionEvent(action: 'drops_card_tapped', weekKey: canvas.weekKey)));
                  context.router.push(PlaceRoute(source: 'drops'));
                },
                child: ExcludeSemantics(
                  child: SizedBox(
                    width: _tileWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        AspectRatio(
                          aspectRatio: _phoneAspect,
                          child: PrismImageTile(
                            url: canvas.thumbUrl,
                            borderRadius: radius,
                            memCacheHeight: memCacheHeight,
                          ),
                        ),
                        const SizedBox(height: PrismSpace.xs),
                        Text(credits, style: PrismTextStyles.caption(context)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
