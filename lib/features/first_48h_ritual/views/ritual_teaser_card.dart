import 'dart:ui' as ui;

import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/first_48h_ritual/domain/ritual_models.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// "Tomorrow's 9 AM Drop" blurred-palette teaser card with earned notification opt-in.
///
/// Strictly contains zero [Glint] widgets to keep the artwork preview calm and editorial.
/// Notification permission is NEVER requested automatically; [onRemindTap] runs only on explicit button tap.
class RitualTeaserCard extends StatelessWidget {
  const RitualTeaserCard({
    super.key,
    required this.drop,
    required this.onRemindTap,
    required this.onDismiss,
    this.busy = false,
  });

  final RitualDropPreview drop;
  final VoidCallback onRemindTap;
  final VoidCallback onDismiss;
  final bool busy;

  static const double _blurSigma = 28;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<Color> swatches = _resolveSwatches(cs, drop.paletteArgb);
    final String styleLabel = drop.styleLabel.trim().isEmpty ? l10n.ritual48hDefaultStyleLabel : drop.styleLabel.trim();
    final String formattedTime = DateFormat.jm(l10n.localeName).format(drop.unlockAtUtc.toLocal());

    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(header: true, child: Text(l10n.ritual48hTeaserTitle, style: PrismTextStyles.sectionTitle(context))),
          const SizedBox(height: PrismSpace.md),
          Semantics(
            image: true,
            label: l10n.ritual48hTeaserPaletteSemantic,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(PrismRadius.md),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: _blurSigma, sigmaY: _blurSigma),
                      child: _BlurredCanvas(imageUrl: drop.thumbnailUrl, swatches: swatches),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[cs.scrim.withValues(alpha: 0.08), cs.scrim.withValues(alpha: 0.36)],
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: PrismSpace.sm,
                      bottom: PrismSpace.sm,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.scrim.withValues(alpha: 0.52),
                          borderRadius: BorderRadius.circular(PrismRadius.pill),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm, vertical: PrismSpace.xxs),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(PrismIcons.schedule, size: 14, color: PrismColors.onPrimary),
                              const SizedBox(width: PrismSpace.xxs),
                              Text(
                                l10n.ritual48hTeaserUnlocksAt(formattedTime),
                                style: PrismTextStyles.caption(
                                  context,
                                ).copyWith(color: PrismColors.onPrimary, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: PrismSpace.sm),
          Row(
            children: <Widget>[
              for (int i = 0; i < swatches.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: PrismSpace.xxs),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: swatches[i],
                      borderRadius: BorderRadius.circular(PrismRadius.pill),
                    ),
                    child: const SizedBox(height: 8),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: PrismSpace.sm),
          Text(l10n.ritual48hTeaserStyleTag(styleLabel), style: PrismTextStyles.cardTitle(context)),
          const SizedBox(height: PrismSpace.xxs),
          Text(l10n.ritual48hTeaserSubline, style: PrismTextStyles.body(context)),
          const SizedBox(height: PrismSpace.lg),
          PrismButton(
            label: l10n.ritual48hTeaserRemindCta,
            icon: PrismIcons.notifications,
            expand: true,
            loading: busy,
            onPressed: busy ? null : onRemindTap,
          ),
          const SizedBox(height: PrismSpace.xxs),
          PrismButton(
            label: l10n.ritual48hTeaserDismissCta,
            variant: PrismButtonVariant.ghost,
            size: PrismButtonSize.compact,
            expand: true,
            onPressed: busy ? null : onDismiss,
          ),
        ],
      ),
    );
  }

  static List<Color> _resolveSwatches(ColorScheme cs, List<int> paletteArgb) {
    if (paletteArgb.length >= 2) {
      return paletteArgb
          .take(4)
          .map((int argb) => Color.fromARGB((argb >> 24) & 0xFF, (argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF))
          .toList(growable: false);
    }
    return <Color>[cs.primary, cs.secondary, cs.tertiary, cs.surfaceContainerHighest];
  }
}

class _BlurredCanvas extends StatelessWidget {
  const _BlurredCanvas({required this.imageUrl, required this.swatches});

  final String imageUrl;
  final List<Color> swatches;

  @override
  Widget build(BuildContext context) {
    final Widget gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: swatches.length >= 2 ? swatches : <Color>[swatches.first, swatches.first],
        ),
      ),
    );
    final String trimmed = imageUrl.trim();
    if (trimmed.isEmpty || (!trimmed.startsWith('http://') && !trimmed.startsWith('https://'))) {
      return gradient;
    }
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        gradient,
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

/// Presents "Tomorrow's 9 AM Drop" teaser sheet right after the setup hook card.
///
/// Returns `true` if the user tapped `"Remind me at 9:00 AM"`, or `false` if they chose `"I'll check back"` / closed.
Future<bool> showRitualTeaserSheet(
  BuildContext context, {
  required RitualDropPreview drop,
  required Future<void> Function() onRemindTap,
}) async {
  final bool? optedIn = await showPrismSheet<bool>(
    context,
    routeName: 'ritual_48h_teaser_sheet',
    detents: const <PrismSheetDetent>[PrismSheetDetent.fit],
    builder: (BuildContext sheetContext) => _RitualTeaserSheetContent(drop: drop, onRemindTap: onRemindTap),
  );
  return optedIn ?? false;
}

class _RitualTeaserSheetContent extends StatefulWidget {
  const _RitualTeaserSheetContent({required this.drop, required this.onRemindTap});

  final RitualDropPreview drop;
  final Future<void> Function() onRemindTap;

  @override
  State<_RitualTeaserSheetContent> createState() => _RitualTeaserSheetContentState();
}

class _RitualTeaserSheetContentState extends State<_RitualTeaserSheetContent> {
  bool _busy = false;

  Future<void> _handleRemind() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onRemindTap();
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PrismSheetBody(
      child: RitualTeaserCard(
        drop: widget.drop,
        busy: _busy,
        onRemindTap: _handleRemind,
        onDismiss: () => Navigator.of(context).pop(false),
      ),
    );
  }
}
