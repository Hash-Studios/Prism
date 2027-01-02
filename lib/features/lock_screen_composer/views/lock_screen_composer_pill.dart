import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Single quiet status pill summarizing Lock Screen readability, Depth, and Spatial clearance.
///
/// Never blocks Set or Save. Tapping opens the composer tray or triggers one-tap Auto-Frame.
class LockScreenComposerPill extends StatelessWidget {
  const LockScreenComposerPill({super.key, required this.assessment, required this.isTrayOpen, required this.onTap});

  final LockScreenAssessment assessment;
  final bool isTrayOpen;
  final VoidCallback onTap;

  String _label(AppLocalizations l10n) => switch (assessment.chipKind) {
    LockScreenChipKind.ready => l10n.lscChipReady,
    LockScreenChipKind.clockHardToRead => l10n.lscChipClockHardToRead,
    LockScreenChipKind.subjectCrowdsClock => l10n.lscChipSubjectCrowdsClock,
    LockScreenChipKind.shiftForDepth => l10n.lscChipShiftForDepth,
    LockScreenChipKind.addTopShade => l10n.lscChipAddTopShade,
  };

  IconData _icon() => switch (assessment.chipKind) {
    LockScreenChipKind.ready => PrismIcons.checkCircle,
    LockScreenChipKind.clockHardToRead || LockScreenChipKind.addTopShade => PrismIcons.contrast,
    LockScreenChipKind.subjectCrowdsClock => PrismIcons.layers,
    LockScreenChipKind.shiftForDepth => PrismIcons.crop,
  };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool isIssue = assessment.hasIssue;
    final bool isAmoled = scheme.surface.toARGB32() == 0xFF000000;
    final Color background = isTrayOpen
        ? scheme.primaryContainer
        : isIssue
        ? Color.alphaBlend(
            PrismColors.warning.withValues(alpha: isAmoled ? 0.14 : 0.12),
            scheme.surface.withValues(alpha: 0.94),
          )
        : scheme.surface.withValues(alpha: 0.92);
    final Color foreground = isTrayOpen ? scheme.onPrimaryContainer : scheme.onSurface;
    final Color iconColor = isTrayOpen
        ? scheme.primary
        : isIssue
        ? PrismColors.warning
        : scheme.primary;
    final String label = _label(l10n);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: context.motion(PrismDurations.base),
      curve: PrismCurves.enter,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.95 + 0.05 * t, child: child),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 340, minHeight: prismTapTarget(context)),
        child: Semantics(
          button: true,
          toggled: isTrayOpen,
          label: label,
          hint: l10n.lscChipHint,
          excludeSemantics: true,
          onTap: onTap,
          child: PressScale(
            child: Material(
              color: background,
              shape: StadiumBorder(
                side: BorderSide(
                  color: isTrayOpen
                      ? scheme.primary.withValues(alpha: 0.45)
                      : scheme.onSurface.withValues(alpha: isAmoled ? 0.16 : 0.10),
                ),
              ),
              child: InkWell(
                key: ValueKey<String>('lsc-pill-${assessment.chipKind.name}'),
                customBorder: const StadiumBorder(),
                onTap: () {
                  PrismHaptics.selection();
                  onTap();
                },
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    PrismSpace.sm,
                    PrismSpace.xs,
                    PrismSpace.md,
                    PrismSpace.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(_icon(), size: 16, color: iconColor),
                      const SizedBox(width: PrismSpace.xs),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTextStyles.caption(context).copyWith(color: foreground),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
