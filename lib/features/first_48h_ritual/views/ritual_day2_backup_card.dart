import 'package:Prism/core/widgets/prism/prism_ui.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:flutter/material.dart';

/// Day-2 soft account backup card for anonymous users who completed a 3-day streak.
///
/// Includes 1 editorial [Glint] mark (56px) alongside plain text and a neutral `"Stay anonymous"` exit.
class RitualDay2BackupCard extends StatelessWidget {
  const RitualDay2BackupCard({super.key, required this.onSignIn, required this.onDismiss});

  final VoidCallback onSignIn;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              const Glint(mood: GlintMood.proud, size: 56),
              const SizedBox(width: PrismSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text(l10n.ritual48hDay2BackupTitle, style: PrismTextStyles.cardTitle(context)),
                    ),
                    const SizedBox(height: PrismSpace.xxs),
                    Text(l10n.ritual48hDay2BackupBody, style: PrismTextStyles.body(context)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpace.md),
          PrismButton(label: l10n.ritual48hDay2BackupCta, expand: true, onPressed: onSignIn),
          const SizedBox(height: PrismSpace.xxs),
          PrismButton(
            label: l10n.ritual48hDay2BackupDismiss,
            variant: PrismButtonVariant.ghost,
            size: PrismButtonSize.compact,
            expand: true,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

/// Calm Save-4 safety-net banner shown on Day 0 when a user has spent all 3 welcome saves.
class RitualSave4Banner extends StatelessWidget {
  const RitualSave4Banner({super.key, required this.pushAlreadyEnabled, this.onNotifyTap});

  final bool pushAlreadyEnabled;
  final VoidCallback? onNotifyTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return PrismCard(
      padding: const EdgeInsets.all(PrismSpace.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(PrismIcons.schedule, size: 20, color: cs.primary),
              const SizedBox(width: PrismSpace.xs),
              Expanded(child: Text(l10n.ritual48hSave4NudgeBody, style: PrismTextStyles.body(context))),
            ],
          ),
          if (!pushAlreadyEnabled && onNotifyTap != null) ...<Widget>[
            const SizedBox(height: PrismSpace.sm),
            PrismButton(
              label: l10n.ritual48hSave4NotifyCta,
              variant: PrismButtonVariant.tonal,
              size: PrismButtonSize.compact,
              onPressed: onNotifyTap,
            ),
          ],
        ],
      ),
    );
  }
}
