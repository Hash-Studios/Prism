import 'dart:io';
import 'dart:ui' as ui;

import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Day-1 and Day-2 morning reveal card that smoothly unblurs the unlocked wallpaper.
///
/// Strictly contains zero [Glint] widgets on the artwork canvas, and skips blur animation under Reduce Motion.
class RitualRevealCard extends StatelessWidget {
  const RitualRevealCard({
    super.key,
    required this.drop,
    required this.onClaim,
    required this.onMoreLikeThis,
    this.busy = false,
    this.claimed = false,
    this.streakDay = 2,
    this.targetPlatformOverride,
  });

  final RitualDropPreview drop;
  final VoidCallback onClaim;
  final VoidCallback onMoreLikeThis;
  final bool busy;
  final bool claimed;
  final int streakDay;

  @visibleForTesting
  final TargetPlatform? targetPlatformOverride;

  static const double _initialBlurSigma = 28;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool reduceMotion = context.reduceMotion;
    final TargetPlatform platform = targetPlatformOverride ?? defaultTargetPlatform;
    final String primaryLabel = platform == TargetPlatform.android
        ? l10n.ritual48hRevealSetCta
        : l10n.ritual48hRevealSaveCta;
    final List<Color> swatches = _paletteColors(cs, drop.paletteArgb);

    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(PrismRadius.md),
            child: AspectRatio(
              aspectRatio: 9 / 12,
              child: TweenAnimationBuilder<double>(
                key: ValueKey<String>('reveal-${drop.dropId}-${drop.wallpaperId}-$reduceMotion'),
                tween: Tween<double>(begin: reduceMotion ? 0 : _initialBlurSigma, end: 0),
                duration: context.motion(PrismDurations.slow),
                curve: PrismCurves.enter,
                builder: (BuildContext context, double sigma, Widget? child) {
                  if (sigma <= 0.05) return child!;
                  return ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                    child: child,
                  );
                },
                child: _RevealArtwork(imageUrl: drop.thumbnailUrl, swatches: swatches),
              ),
            ),
          ),
          const SizedBox(height: PrismSpace.md),
          Text(l10n.ritual48hRevealSubline, style: PrismTextStyles.body(context)),
          const SizedBox(height: PrismSpace.md),
          if (claimed) ...<Widget>[
            Row(
              children: <Widget>[
                Icon(PrismIcons.localFireDepartmentFilled, size: 18, color: cs.primary),
                const SizedBox(width: PrismSpace.xs),
                Expanded(
                  child: Text(l10n.ritual48hRevealStreakActive(streakDay), style: PrismTextStyles.cardTitle(context)),
                ),
              ],
            ),
            if (drop.ritualDay == 1) ...<Widget>[
              const SizedBox(height: PrismSpace.xxs),
              Text(l10n.ritual48hRevealNextDrop, style: PrismTextStyles.caption(context)),
            ],
          ] else ...<Widget>[
            PrismButton(
              label: primaryLabel,
              icon: platform == TargetPlatform.android ? PrismIcons.wallpaper : PrismIcons.download,
              expand: true,
              loading: busy,
              onPressed: busy ? null : onClaim,
            ),
            const SizedBox(height: PrismSpace.xs),
            PrismButton(
              label: l10n.ritual48hRevealMoreLikeThis,
              variant: PrismButtonVariant.ghost,
              size: PrismButtonSize.compact,
              expand: true,
              onPressed: busy ? null : onMoreLikeThis,
            ),
          ],
        ],
      ),
    );
  }

  static List<Color> _paletteColors(ColorScheme cs, List<int> paletteArgb) {
    if (paletteArgb.length >= 2) {
      return paletteArgb
          .take(4)
          .map((int argb) => Color.fromARGB((argb >> 24) & 0xFF, (argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF))
          .toList(growable: false);
    }
    return <Color>[cs.primaryContainer, cs.surfaceContainerHigh];
  }
}

class _RevealArtwork extends StatelessWidget {
  const _RevealArtwork({required this.imageUrl, required this.swatches});

  final String imageUrl;
  final List<Color> swatches;

  @override
  Widget build(BuildContext context) {
    final Widget fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: swatches.length >= 2 ? swatches : <Color>[swatches.first, swatches.first],
        ),
      ),
    );
    final String trimmed = imageUrl.trim();
    // A wallpaper that ships with the app has a file path.
    final bool isFile = trimmed.startsWith('/');
    if (!isFile && !trimmed.startsWith('http://') && !trimmed.startsWith('https://')) return fallback;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        fallback,
        if (isFile)
          Image.file(File(trimmed), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())
        else
          CachedNetworkImage(
            imageUrl: trimmed,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => const SizedBox.shrink(),
            placeholder: (_, _) => const SizedBox.shrink(),
          ),
      ],
    );
  }
}

/// What a tap on the claim button did. A [replacement] is the drop to show now, because the server refused the last one.
typedef RitualClaimResult = ({bool claimed, RitualDropPreview? replacement});

const RitualClaimResult ritualClaimFailed = (claimed: false, replacement: null);

/// Presents the unlocked Day-1 or Day-2 morning reveal in a calm bottom sheet.
Future<bool> showRitualRevealSheet(
  BuildContext context, {
  required RitualDropPreview drop,
  required Future<RitualClaimResult> Function(RitualDropPreview drop) onClaim,
  required VoidCallback onMoreLikeThis,
  int streakDay = 2,
}) async {
  final bool? claimed = await showPrismSheet<bool>(
    context,
    routeName: 'ritual_48h_reveal_sheet',
    builder: (BuildContext sheetContext) =>
        _RitualRevealSheetContent(drop: drop, onClaim: onClaim, onMoreLikeThis: onMoreLikeThis, streakDay: streakDay),
  );
  return claimed ?? false;
}

class _RitualRevealSheetContent extends StatefulWidget {
  const _RitualRevealSheetContent({
    required this.drop,
    required this.onClaim,
    required this.onMoreLikeThis,
    required this.streakDay,
  });

  final RitualDropPreview drop;
  final Future<RitualClaimResult> Function(RitualDropPreview drop) onClaim;
  final VoidCallback onMoreLikeThis;
  final int streakDay;

  @override
  State<_RitualRevealSheetContent> createState() => _RitualRevealSheetContentState();
}

class _RitualRevealSheetContentState extends State<_RitualRevealSheetContent> {
  late RitualDropPreview _drop = widget.drop;
  bool _busy = false;
  bool _claimed = false;

  Future<void> _handleClaim() async {
    if (_busy || _claimed) return;
    setState(() => _busy = true);
    try {
      final RitualClaimResult result = await widget.onClaim(_drop);
      if (mounted) {
        setState(() {
          _claimed = result.claimed;
          _drop = result.replacement ?? _drop;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      title: context.l10n.ritual48hHomeStripReadyTitle,
      child: RitualRevealCard(
        drop: _drop,
        busy: _busy,
        claimed: _claimed,
        streakDay: widget.streakDay,
        onClaim: _handleClaim,
        onMoreLikeThis: () {
          Navigator.of(context).pop(_claimed);
          widget.onMoreLikeThis();
        },
      ),
    );
  }
}
