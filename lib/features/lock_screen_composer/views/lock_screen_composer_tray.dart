import 'package:Prism/core/wallpaper/wall_spatial.dart';
import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/features/lock_screen_composer/domain/lock_screen_composer_models.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';

/// User choice when saving or setting while Pro depth-aware top shade is active on a free account.
enum ProDepthScrimChoice { useStandardFree, unlockPro }

/// Calm inline sheet offering a free uniform top shade fallback or Prism Pro unlock.
Future<ProDepthScrimChoice?> showProDepthScrimChoiceSheet(BuildContext context) {
  final AppLocalizations l10n = context.l10n;
  return showPrismSheet<ProDepthScrimChoice>(
    context,
    useRootNavigator: true,
    routeName: 'lsc_pro_scrim_choice',
    builder: (sheetContext) => PrismSheetBody(
      title: l10n.lscProScrimTitle,
      message: l10n.lscProScrimBody,
      actions: <Widget>[
        PrismButton(
          key: const ValueKey<String>('lsc-pro-scrim-standard'),
          label: l10n.lscProScrimUseStandard,
          expand: true,
          onPressed: () => Navigator.of(sheetContext).pop(ProDepthScrimChoice.useStandardFree),
        ),
        PrismButton(
          key: const ValueKey<String>('lsc-pro-scrim-unlock'),
          label: l10n.lscProScrimUnlockPro,
          variant: PrismButtonVariant.tonal,
          expand: true,
          onPressed: () => Navigator.of(sheetContext).pop(ProDepthScrimChoice.unlockPro),
        ),
      ],
    ),
  );
}

/// Compact expandable Lock Screen composer tray: live status strip + at most three controls.
class LockScreenComposerTray extends StatelessWidget {
  const LockScreenComposerTray({
    super.key,
    required this.assessment,
    required this.transform,
    required this.hasDepthMap,
    required this.isTiltActive,
    required this.usedAutoFrame,
    required this.onAutoFrame,
    required this.onReset,
    required this.onScrimChanged,
    required this.onDepthMaskToggled,
    required this.onTiltToggled,
    this.platform,
  });

  final LockScreenAssessment assessment;
  final ComposerTransform transform;
  final bool hasDepthMap;
  final bool isTiltActive;
  final bool usedAutoFrame;
  final VoidCallback onAutoFrame;
  final VoidCallback onReset;
  final ValueChanged<ScrimStrength> onScrimChanged;
  final ValueChanged<bool> onDepthMaskToggled;
  final ValueChanged<bool> onTiltToggled;
  final TargetPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TargetPlatform activePlatform = platform ?? defaultTargetPlatform;
    final bool isAmoled = scheme.surface.toARGB32() == 0xFF000000;
    final bool showDepthPill = activePlatform == TargetPlatform.iOS && assessment.depthStatus != null;
    final bool showSpatialPill = assessment.spatialTier != null;

    return DecoratedBox(
      key: const ValueKey<String>('lsc-composer-tray'),
      decoration: BoxDecoration(
        color: isAmoled ? scheme.surface : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(PrismRadius.lg),
        border: Border.all(color: scheme.onSurface.withValues(alpha: isAmoled ? 0.14 : 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PrismSpace.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Live status strip.
            Wrap(
              spacing: PrismSpace.xs,
              runSpacing: PrismSpace.xxs,
              children: <Widget>[
                _StatusBadge(
                  key: const ValueKey<String>('lsc-status-clock'),
                  label: l10n.lscStatusClock,
                  value: assessment.readability == ClockReadabilityStatus.clear
                      ? l10n.lscStatusClockClear
                      : l10n.lscStatusClockLowContrast,
                  healthy: assessment.readability == ClockReadabilityStatus.clear,
                ),
                if (showDepthPill)
                  _StatusBadge(
                    key: const ValueKey<String>('lsc-status-depth'),
                    label: l10n.lscStatusDepth,
                    value: switch (assessment.depthStatus!) {
                      DepthEffectStatus.auto => l10n.lscStatusDepthAuto,
                      DepthEffectStatus.menu => l10n.lscStatusDepthMenu,
                      DepthEffectStatus.off => l10n.lscStatusDepthOff,
                    },
                    healthy: assessment.depthStatus == DepthEffectStatus.auto,
                  ),
                if (showSpatialPill)
                  _StatusBadge(
                    key: const ValueKey<String>('lsc-status-spatial'),
                    label: l10n.lscStatusSpatial,
                    value: switch (assessment.spatialTier!) {
                      SpatialClockSafeTier.clear => l10n.lscStatusSpatialClear,
                      SpatialClockSafeTier.layered => l10n.lscStatusSpatialLayered,
                      SpatialClockSafeTier.crowded => l10n.lscStatusSpatialCrowded,
                    },
                    healthy: assessment.spatialTier != SpatialClockSafeTier.crowded,
                  ),
              ],
            ),
            const SizedBox(height: PrismSpace.sm),
            // Control 1: Auto-Frame / Reset.
            Row(
              children: <Widget>[
                Expanded(
                  child: PrismButton(
                    key: const ValueKey<String>('lsc-action-auto-frame'),
                    label: l10n.lscActionAutoFrame,
                    icon: PrismIcons.crop,
                    size: PrismButtonSize.compact,
                    variant: usedAutoFrame ? PrismButtonVariant.primary : PrismButtonVariant.tonal,
                    expand: true,
                    onPressed: onAutoFrame,
                  ),
                ),
                if (!transform.isIdentity || usedAutoFrame) ...<Widget>[
                  const SizedBox(width: PrismSpace.xs),
                  PrismButton(
                    key: const ValueKey<String>('lsc-action-reset'),
                    label: l10n.lscActionReset,
                    icon: PrismIcons.restore,
                    size: PrismButtonSize.compact,
                    variant: PrismButtonVariant.ghost,
                    onPressed: onReset,
                  ),
                ],
              ],
            ),
            const SizedBox(height: PrismSpace.sm),
            // Control 2: Top shade preset + optional Behind subject depth mask toggle.
            Row(
              children: <Widget>[
                Text(
                  l10n.lscControlTopShade,
                  style: PrismTextStyles.caption(context).copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(width: PrismSpace.sm),
                Expanded(
                  child: PrismSegmented<ScrimStrength>(
                    key: const ValueKey<String>('lsc-control-top-shade'),
                    values: ScrimStrength.values,
                    selected: transform.scrimStrength,
                    labelOf: (value) => switch (value) {
                      ScrimStrength.off => l10n.lscShadeOff,
                      ScrimStrength.soft => l10n.lscShadeSoft,
                      ScrimStrength.deep => l10n.lscShadeDeep,
                    },
                    onChanged: onScrimChanged,
                  ),
                ),
              ],
            ),
            if (hasDepthMap) ...<Widget>[
              const SizedBox(height: PrismSpace.xs),
              // Secondary toggles inside controls 2 and 3: Behind subject & 3D tilt.
              Wrap(
                spacing: PrismSpace.xs,
                runSpacing: PrismSpace.xxs,
                children: <Widget>[
                  PrismChip(
                    key: const ValueKey<String>('lsc-toggle-behind-subject'),
                    label: l10n.lscControlBehindSubject,
                    icon: PrismIcons.layers,
                    compact: true,
                    selected: transform.depthAwareScrim && transform.scrimStrength != ScrimStrength.off,
                    onTap: () {
                      final bool next = !(transform.depthAwareScrim && transform.scrimStrength != ScrimStrength.off);
                      onDepthMaskToggled(next);
                    },
                  ),
                  PrismChip(
                    key: const ValueKey<String>('lsc-toggle-tilt-3d'),
                    label: l10n.lscControlTilt3d,
                    icon: PrismIcons.viewInAr,
                    compact: true,
                    selected: isTiltActive,
                    onTap: () => onTiltToggled(!isTiltActive),
                  ),
                ],
              ),
            ],
            if (!transform.isIdentity) ...<Widget>[
              const SizedBox(height: PrismSpace.xxs),
              Text(
                l10n.lscCompareHint,
                textAlign: TextAlign.center,
                style: PrismTextStyles.caption(context).copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({super.key, required this.label, required this.value, required this.healthy});

  final String label;
  final String value;
  final bool healthy;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color dotColor = healthy ? scheme.primary : PrismColors.warning;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(PrismRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PrismSpace.sm, vertical: PrismSpace.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 6),
            ),
            const SizedBox(width: PrismSpace.xxs),
            Text(label, style: PrismTextStyles.caption(context).copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(width: PrismSpace.xxs),
            Text(value, style: PrismTextStyles.caption(context).copyWith(color: scheme.onSurface)),
          ],
        ),
      ),
    );
  }
}
