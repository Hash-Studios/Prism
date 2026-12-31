import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/setups/domain/home_setup.dart';
import 'package:Prism/features/setups/views/setup_labels.dart';
import 'package:Prism/features/setups/views/widgets/setup_heart.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Width over height of a setup tile: the shape of a phone screen.
const double setupTileAspect = 9 / 19.5;

/// A screenshot in a tile. It keeps the top of a taller one, where the widgets are.
class SetupPicture extends StatelessWidget {
  const SetupPicture({super.key, required this.url, this.radius = PrismRadius.tile});

  final String url;
  final double radius;

  @override
  Widget build(BuildContext context) =>
      PrismImageTile(url: url, borderRadius: BorderRadius.circular(radius), alignment: Alignment.topCenter);
}

/// A setup in a grid or a rail: the Home Screen, the name, a line under it, and a heart.
class SetupTile extends StatelessWidget {
  const SetupTile({
    super.key,
    required this.setup,
    required this.caption,
    required this.onTap,
    required this.surface,
    this.showHeart = true,
  });

  final HomeSetup setup;
  final String caption;
  final VoidCallback onTap;
  final String surface;
  final bool showHeart;

  /// The height of the text under the picture.
  static double captionHeight(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    return PrismSpace.xs + scaler.scale(16) * 1.3 + scaler.scale(13) * 1.35 + PrismSpace.sm;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final Widget text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(setup.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PrismTextStyles.rowTitle(context)),
        Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: PrismTextStyles.caption(context)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: PressScale(
            scale: 0.97,
            child: Semantics(
              button: true,
              image: true,
              label: l10n.setupsTileLabel(setup.name, setup.creatorName, setup.platform.label(l10n)),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: SetupPicture(url: setup.home.thumbUrl),
              ),
            ),
          ),
        ),
        SizedBox(
          height: captionHeight(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: PrismSpace.xxs, top: PrismSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: ExcludeSemantics(
                    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: text),
                  ),
                ),
                if (showHeart) SetupHeart(setup: setup, surface: surface),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
